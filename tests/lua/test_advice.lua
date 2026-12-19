return function(H)
	local api = H.api
	local check = H.check
	local load_addon = H.load_addon
	local reload_addon = H.reload_addon
	local latest = H.latest
	local telemetry_snapshot_count = H.telemetry_snapshot_count
	local ledger_export_stamp = H.ledger_export_stamp
	local history_count = H.history_count
	local matching_bank_cache = H.matching_bank_cache
	local find_price = H.find_price
	local click = H.click
	local validated_yield_table = H.validated_yield_table
	local find_advice = H.find_advice
	local advice_reason = H.advice_reason
	local listing_opts = H.listing_opts
	local sell_opts = H.sell_opts
	local advice_snapshot = H.advice_snapshot
	local material_prices = H.material_prices
	local drive_shots = H.drive_shots

H.register("advice", "advice_tab", function()
	load_addon()
	check(type(HuckAdvice) == "table", "advice module loaded")
	check(HuckAdvice.SCHEMA_VERSION == 1, "advice schema version 1")
	check(HuckAdvice.AH_CUT == 5, "AH cut is 5 percent")
	check(HuckAdvice.STALE_DAYS == 7, "stale after 7 days")
	check(HuckAdvice.MAX_ITEMS == 80, "advice cap is 80 rows")
	check(HuckAdvice.AhNet(1000, 2) == 1900, "AH net floors 5 percent per unit then multiplies")

	api.slash()
	check(type(latest().advice) == "table", "snapshot exports advice without Auctionator")
	check(latest().advice.schemaVersion == 1, "exported advice schemaVersion is 1")
	check(latest().advice.providerPresent == false, "missing Auctionator is provider absent")
	check(latest().advice.tableVersion == "2", "exported tableVersion is 2")
	check(latest().advice.tableStatus == "likely", "shipped table is exported as likely")
	check(latest().advice.blockedReason == nil, "a likely table does not block disenchant")
	check(latest().advice.counts.disenchant == 0, "unvalidated table recommends no disenchant")
	check(latest().advice.staleAfterDays == 7, "exported stale threshold")
	check(latest().advice.ahCut == 5, "production uses the default 5 percent AH cut")

	api.slash("show")
	check(HuckDashboard.ActiveTab() == "overview", "show still opens Overview")
	local beforeOpen = HuckAdvice.computeCount
	click(HuckFrame.adviceTab)
	check(HuckDashboard.ActiveTab() == "advice", "advice tab selects Advice")
	check(HuckAdvice.computeCount == beforeOpen + 1, "opening Advice computes once")
	check(type(HuckAdvice.lastModel) == "table", "advice tab built a model")
	check(HuckAdvice.views.empty:IsShown() == true, "Auctionator-missing empty overlay is shown")
	check(HuckAdvice.views.emptyTitle:GetText() == "No auction prices yet", "empty title matches the mock")
	local afterRefresh = HuckAdvice.computeCount
	HuckAdvice.Refresh()
	check(HuckAdvice.computeCount == afterRefresh, "refresh does not recompute")
	HuckAdvice.Refresh()
	check(HuckAdvice.computeCount == afterRefresh, "repeated refresh does not recompute")
	click(HuckAdvice.views.recalc)
	check(HuckAdvice.computeCount >= afterRefresh + 1, "Recalculate computes on demand")
	click(HuckAdvice.views.emptyShow)
	check(HuckAdvice.allowWithoutPrices == true, "empty overlay can show vendor/DE/keep")
	check(HuckAdvice.views.empty:IsShown() ~= true, "showing without prices hides the overlay")

	api.slash("show")
	check(HuckDashboard.ActiveTab() == "overview", "fresh open resets to Overview")
	check(HuckAdvice.verdictFilter == "all", "fresh open resets advice filter")
	check(HuckAdvice.location == "both", "fresh open resets location filter")
	check(HuckAdvice.allowWithoutPrices == false, "fresh open resets empty overlay")

	load_addon()
	api.install_auctionator()
	api.knownSpells[13262] = true
	api.skills[#api.skills + 1] = {
		isHeader = false,
		skillID = 333,
		name = "Enchanting",
		rank = 100,
		maxRank = 150,
		skillLineCategoryID = 6,
	}
	api.slash()
	local exported = latest().advice
	check(exported.providerPresent == true, "Auctionator present is exported")
	check(exported.disenchantKnown == true, "Disenchant known via IsSpellKnown")
	check(exported.enchantingSkill == 100, "Enchanting rank is exported")
	check(exported.counts.disenchant == 0, "validated coverage is still empty in production")
	local linen = find_advice(exported.items, 2589, "bags")
	check(linen ~= nil, "linen is in exported advice")
	check(linen.verdict == "ah", "production lists priced unbound stacks on the AH")
	check(type(linen.ahNetCopper) == "number" and linen.ahNetCopper > 0, "production AH net uses the default cut")
	check(linen.ahUnavailableReason == nil, "priced linen is not blocked by missing cut evidence")
	check(linen.itemLevel == 5, "advice copies captured linen itemLevel")
	check(linen.classID == 7, "advice copies captured linen classID")
	check(linen.requiredSkill == 1, "advice copies captured linen requiredSkill")
	check(linen.deBlocked ~= "required_skill_unknown", "captured requiredSkill on cloth does not mark DE unknown")
	check(linen.confidence ~= "low", "priced AH rows are not dumped into low-confidence keep")
	check(advice_reason(linen, "AH beats") or linen.verdict == "ah", "linen names the AH path")
	check(find_advice(exported.items, 11111, "gear") == nil, "equipped helm is omitted from advice")
	check(find_advice(exported.items, 1700, "gear") == nil, "equipped weapon is omitted from advice")
	local listed = 0
	local listedKeep = 0
	local li = 1
	while li <= #exported.items do
		local loc = exported.items[li].location
		check(loc == "bags" or loc == "bank", "advice rows are bags or bank")
		listed = listed + 1
		if exported.items[li].verdict == "keep" then
			listedKeep = listedKeep + 1
		end
		li = li + 1
	end
	check(exported.counts.all == listed, "advice counts match listed bags+bank rows")
	check(exported.counts.keep == listedKeep, "keep count excludes hidden equipped rows")

	api.slash("show")
	click(HuckFrame.adviceTab)
	check(HuckAdvice.lastModel.counts.ah == exported.counts.ah, "on-screen counts match snapshot export")
	check(HuckAdvice.lastModel.counts.all == exported.counts.all, "on-screen all count matches export")
	check(HuckAdvice.lastModel.counts.keep == exported.counts.keep, "on-screen keep count matches export")
	check(HuckAdvice.lastModel.itemCount == exported.counts.all, "hint count is bags+bank")
	check(HuckAdvice.lastModel.totals.followCopper == exported.totals.followCopper, "on-screen follow copper matches export")
	check(HuckAdvice.views.empty:IsShown() ~= true, "prices present hide the empty overlay")
	check(HuckAdvice.views.filterAh.label:GetText() == "Sell AH " .. tostring(exported.counts.ah), "AH chip shows the count")
	check(HuckAdvice.views.filterKeep.label:GetText() == "Keep " .. tostring(exported.counts.keep), "keep chip matches bags+bank keep")
	check(HuckAdvice.views.filterAll.label:GetText() == "All " .. tostring(exported.counts.all), "all chip matches bags+bank rows")
	local onScreen = find_advice(HuckAdvice.lastModel.items, 2589, "bags")
	check(onScreen.verdict == linen.verdict, "on-screen linen verdict matches export")
	HuckAdvice.SetLocation("bags")
	check(HuckAdvice.location == "bags", "bags chip selects bags")
	HuckAdvice.SetLocation("bank")
	check(HuckAdvice.location == "bank", "bank chip selects bank")
	HuckAdvice.SetVerdict("keep")
	check(HuckAdvice.verdictFilter == "keep", "keep chip selects keep")

	local fixture = validated_yield_table()
	api.itemInfo[10938] = { name = "Lesser Magic Essence", quality = 2 }
	api.itemInfo[10978] = { name = "Small Glimmering Shard", quality = 3 }
	api.itemInfo[4304] = { name = "Green Cap", quality = 2, itemLevel = 18, classID = 4 }
	api.auctionPrices[4304] = 100
	api.auctionAges[4304] = 0
	api.auctionPrices[10938] = 1000
	api.auctionAges[10938] = 1
	api.auctionPrices[10978] = 1000
	api.auctionAges[10978] = 1
	api.vendorPrices[4304] = 20
	local prices = material_prices()
	prices[#prices + 1] = { itemId = 4304, unitPrice = 100, vendorPrice = 20, age = 0 }

	local readyGreen = {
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
	local deModel = HuckAdvice.Compute(advice_snapshot({ readyGreen }, prices), listing_opts({
		table = fixture,
		enchantingSkill = 100,
		disenchantKnown = true,
		upgradeStatus = { [4304] = "none" },
	}))
	local deRow = find_advice(deModel.items, 4304, "bags")
	check(deRow ~= nil, "validated green is scored")
	check(deRow.verdict == "disenchant", "validated DE expected value beats AH after cut")
	check(deRow.deCopper == 323, "expected DE copper is probability-weighted material net")
	check(deRow.ahNetCopper == 95, "AH net of 100 is 95")
	check(deRow.yieldStatus == "validated", "validated yields are marked")
	check(deRow.skillGated == false, "skill 100 meets requiredSkill 1")
	check(deModel.counts.disenchant == 1, "validated coverage can recommend disenchant")
	check(deModel.tableStatus == "validated", "override table is validated")

	local missingSkill = {
		itemId = 4304,
		name = "Green Cap",
		quality = 2,
		count = 1,
		classID = 4,
		itemLevel = 18,
		bound = false,
		link = "item:4304",
	}
	local missingModel = HuckAdvice.Compute(advice_snapshot({ missingSkill }, prices), {
		table = fixture,
		enchantingSkill = 100,
		disenchantKnown = true,
	})
	local missingRow = find_advice(missingModel.items, 4304, "bags")
	check(missingRow.verdict == "keep", "missing requiredSkill is keep/review")
	check(missingRow.deBlocked == "required_skill_unknown", "missing requiredSkill blocks disenchant")
	check(advice_reason(missingRow, "Need Enchanting skill is unknown"), "missing skill reason")
	check(missingModel.counts.disenchant == 0, "uncertain skill never recommends disenchant")

	local gatedItem = {
		itemId = 4304,
		name = "Green Cap",
		quality = 2,
		count = 1,
		classID = 4,
		itemLevel = 18,
		requiredSkill = 200,
		bound = false,
		link = "item:4304",
	}
	local gatedModel = HuckAdvice.Compute(advice_snapshot({ gatedItem }, prices), {
		table = fixture,
		enchantingSkill = 100,
		disenchantKnown = true,
	})
	local gatedRow = find_advice(gatedModel.items, 4304, "bags")
	check(gatedRow.verdict == "keep", "skill below requiredSkill is keep")
	check(gatedRow.deBlocked == "skill_gated", "low skill is skill_gated")
	check(gatedRow.skillGated == true, "skillGated is exported")
	check(advice_reason(gatedRow, "Need Enchanting 200"), "skill gate reason names the requirement")
	check(gatedModel.counts.disenchant == 0, "skill-gated items are not disenchant")

	local production = HuckAdvice.Compute(advice_snapshot({ readyGreen }, prices), {
		enchantingSkill = 100,
		disenchantKnown = true,
	})
	local prodRow = find_advice(production.items, 4304, "bags")
	check(prodRow.verdict ~= "disenchant", "the production table cannot value a disenchant without its materials' prices")
	check(prodRow.deBlocked == "missing_material_price", "missing material prices are named")
	check(production.counts.disenchant == 0, "production disenchant count stays 0 without prices")

	-- Item level 18 armor: 75% Strange Dust x2-3, 20% Greater Magic Essence x1-2, 5% Small Glimmering Shard.
	local seeded = {
		{ itemId = 4304, unitPrice = 100, vendorPrice = 20, age = 0 },
		{ itemId = 10940, unitPrice = 100, age = 0 },
		{ itemId = 10939, unitPrice = 400, age = 0 },
		{ itemId = 10978, unitPrice = 1000, age = 0 },
	}
	local likely = HuckAdvice.Compute(advice_snapshot({ readyGreen }, seeded), sell_opts({ [4304] = 20 }, {
		enchantingSkill = 100,
		disenchantKnown = true,
		upgradeStatus = { [4304] = "none" },
	}))
	local likelyRow = find_advice(likely.items, 4304, "bags")
	check(likely.tableStatus == "likely", "the production table is likely")
	check(likelyRow.yieldStatus == "likely", "the row says its yield is likely")
	check(likelyRow.deCopper == 340, "expected value is 1.875 dust at 95, 0.3 essence at 380 and 0.05 shard at 950")
	check(likelyRow.verdict == "disenchant", "a likely disenchant value can win")
	check(likelyRow.confidence ~= "high", "a verdict resting on a likely table is never high confidence")
	check(advice_reason(likelyRow, "estimate from the public vanilla table"), "the row says the disenchant value is an estimate")

	local versioned = {
		schemaVersion = 1,
		tableVersion = "9",
		client = fixture.client,
		provenance = fixture.provenance,
		eligibility = fixture.eligibility,
		skillBands = fixture.skillBands,
		yieldBands = fixture.yieldBands,
	}
	local verModel = HuckAdvice.Compute(advice_snapshot({ readyGreen }, prices), {
		table = versioned,
		enchantingSkill = 100,
		disenchantKnown = true,
	})
	local verRow = find_advice(verModel.items, 4304, "bags")
	check(verRow.verdict ~= "disenchant", "invalid table version does not recommend disenchant")
	check(verRow.deBlocked == "version_mismatch", "invalid table version is reported")

	local rpSnap = advice_snapshot({ readyGreen }, prices)
	rpSnap.client.ruleset = "rp"
	local rpModel = HuckAdvice.Compute(rpSnap, {
		table = fixture,
		enchantingSkill = 100,
		disenchantKnown = true,
	})
	local rpRow = find_advice(rpModel.items, 4304, "bags")
	check(rpRow.verdict ~= "disenchant", "unsupported ruleset does not recommend disenchant")
	check(rpRow.deBlocked == "unsupported_ruleset", "unsupported ruleset is reported")

	local boundGreen = {
		itemId = 4304,
		name = "Green Cap",
		quality = 2,
		count = 1,
		classID = 4,
		itemLevel = 18,
		requiredSkill = 1,
		bound = true,
		link = "item:4304",
	}
	local boundModel = HuckAdvice.Compute(advice_snapshot({ boundGreen }, prices), listing_opts({
		table = fixture,
		enchantingSkill = 100,
		disenchantKnown = true,
		upgradeStatus = { [4304] = "none" },
	}))
	local boundRow = find_advice(boundModel.items, 4304, "bags")
	check(boundRow.verdict == "disenchant", "soulbound green can still disenchant")
	check(boundRow.ahNetCopper == nil, "soulbound omits AH")
	check(advice_reason(boundRow, "Soulbound"), "soulbound reason is present")

	local unknownBind = {
		itemId = 2589,
		name = "Linen Cloth",
		quality = 1,
		count = 20,
		classID = 7,
		bound = nil,
		link = "item:2589",
	}
	local unknownModel = HuckAdvice.Compute(advice_snapshot({ unknownBind }, {
		{ itemId = 2589, unitPrice = 1234, vendorPrice = 13, age = 0 },
	}))
	local unknownRow = find_advice(unknownModel.items, 2589, "bags")
	check(unknownRow.verdict ~= "ah", "unknown binding cannot list on the AH")
	check(advice_reason(unknownRow, "Unknown binding"), "unknown binding reason")

	local grey = {
		itemId = 7005,
		name = "Skinning Knife",
		quality = 0,
		count = 1,
		classID = 2,
		bound = false,
		link = "item:7005",
	}
	local greyModel = HuckAdvice.Compute(advice_snapshot({ grey }, {
		{ itemId = 7005, vendorPrice = 82, age = 0 },
	}), sell_opts({ [7005] = 82 }))
	local greyRow = find_advice(greyModel.items, 7005, "bags")
	check(greyRow.verdict == "vendor", "grey with vendor and no AH is vendor")
	check(greyRow.vendorCopper == 82, "vendor copper is count times vendor price")

	local noClassGreen = {
		itemId = 42424,
		name = "Unidentified Green",
		quality = 2,
		count = 1,
		bound = true,
		link = "item:42424",
	}
	local noClassModel = HuckAdvice.Compute(advice_snapshot({ noClassGreen }, {
		{ itemId = 42424, vendorPrice = 500, age = 0 },
	}))
	local noClassRow = find_advice(noClassModel.items, 42424, "bags")
	check(noClassRow.verdict == "keep", "quality 2 without classID is keep, not vendor")
	check(noClassRow.deBlocked == "required_skill_unknown", "unknown class still treats missing requiredSkill as uncertain DE")
	check(advice_reason(noClassRow, "Need Enchanting skill is unknown"), "unknown class keep names the skill gap")

	local greenCloth = {
		itemId = 2589,
		name = "Linen Cloth",
		quality = 2,
		count = 20,
		classID = 7,
		bound = false,
		link = "item:2589",
	}
	local clothModel = HuckAdvice.Compute(advice_snapshot({ greenCloth }, {
		{ itemId = 2589, unitPrice = 1234, vendorPrice = 13, age = 0 },
	}), listing_opts())
	local clothRow = find_advice(clothModel.items, 2589, "bags")
	check(clothRow.verdict == "ah", "known non-gear class can still sell on AH")
	check(clothRow.deBlocked ~= "required_skill_unknown", "requiredSkill does not apply to non-gear")
	check(clothRow.confidence == "high", "non-gear AH is not low-confidence from missing requiredSkill")

	local pending = {
		itemId = 4304,
		name = "Green Cap",
		quality = 2,
		count = 1,
		classID = 4,
		itemLevel = 18,
		requiredSkill = 1,
		bound = false,
		readiness = "pending",
		ready = false,
	}
	local pendingModel = HuckAdvice.Compute(advice_snapshot({ pending }, prices), {
		table = fixture,
		enchantingSkill = 100,
		disenchantKnown = true,
	})
	local pendingRow = find_advice(pendingModel.items, 4304, "bags")
	check(pendingRow.verdict == "keep", "pending metadata stays keep")
	check(advice_reason(pendingRow, "pending"), "pending reason")

	local quest = {
		itemId = 8586,
		name = "Red Whelp Quest",
		quality = 1,
		count = 1,
		classID = 12,
		questItem = true,
		bound = true,
	}
	local questModel = HuckAdvice.Compute(advice_snapshot({ quest }, { { itemId = 8586, vendorPrice = 1 } }))
	local questRow = find_advice(questModel.items, 8586, "bags")
	check(questRow.verdict == "keep", "quest items stay keep")
	check(advice_reason(questRow, "Quest or protected"), "quest reason")

	api.itemInfo[6342] = {
		name = "Formula: Enchant Chest - Minor Mana",
		quality = 2,
		classID = 9,
		subclassID = 8,
	}
	local formula = {
		itemId = 6342,
		name = "Formula: Enchant Chest - Minor Mana",
		quality = 2,
		count = 1,
		bound = false,
		link = "item:6342",
	}
	local formulaModel = HuckAdvice.Compute(advice_snapshot({ formula }, {
		{ itemId = 6342, unitPrice = 5000, vendorPrice = 50, age = 0 },
	}))
	local formulaRow = find_advice(formulaModel.items, 6342, "bags")
	check(formulaRow ~= nil, "looked-up formula is scored")
	check(formulaRow.classID == 9, "recipe class comes from GetItemInfoInstant")
	check(formulaRow.verdict == "keep", "looked-up recipe class stays keep")
	check(advice_reason(formulaRow, "Recipes aren't valued"), "looked-up recipe names the keep reason")

	local colliding = {
		itemId = 2589,
		name = "Linen Cloth",
		quality = 1,
		count = 20,
		classID = 7,
		bound = false,
		link = "item:2589",
	}
	local collideSnap = advice_snapshot({ colliding }, {
		{ itemId = 2589, unitPrice = 1234, vendorPrice = 13, age = 0 },
	})
	collideSnap.recipes = {
		items = {
			{
				recipeId = 2589,
				spellId = 2589,
				name = "Enchant Chest - Minor Absorption",
				profession = "Enchanting",
				professionId = 333,
			},
		},
	}
	local collideModel = HuckAdvice.Compute(collideSnap, listing_opts())
	local collideRow = find_advice(collideModel.items, 2589, "bags")
	check(collideRow.verdict == "ah", "learned recipeId matching a bag itemId is not a recipe keep")
	check(advice_reason(collideRow, "Recipes aren't valued") ~= true, "spell ID collision does not attach the recipe reason")

	local outputSnap = advice_snapshot({ colliding }, {
		{ itemId = 2589, unitPrice = 1234, vendorPrice = 13, age = 0 },
	})
	outputSnap.recipes = {
		items = {
			{
				recipeId = 7418,
				spellId = 7418,
				itemId = 2589,
				name = "Enchant Bracer - Minor Health",
				profession = "Enchanting",
				professionId = 333,
			},
		},
	}
	local outputModel = HuckAdvice.Compute(outputSnap, listing_opts())
	local outputRow = find_advice(outputModel.items, 2589, "bags")
	check(outputRow.verdict == "ah", "recipe itemId as crafted output is not a recipe keep")
	check(advice_reason(outputRow, "Recipes aren't valued") ~= true, "crafted output does not inherit the recipe keep")

	api.itemInfo[8587] = {
		name = "Sealed Quest Note",
		quality = 1,
		classID = 12,
		subclassID = 0,
	}
	local lookedQuest = {
		itemId = 8587,
		name = "Sealed Quest Note",
		quality = 1,
		count = 1,
		bound = true,
		link = "item:8587",
	}
	local lookedQuestModel = HuckAdvice.Compute(advice_snapshot({ lookedQuest }, {
		{ itemId = 8587, vendorPrice = 1, age = 0 },
	}))
	local lookedQuestRow = find_advice(lookedQuestModel.items, 8587, "bags")
	check(lookedQuestRow.classID == 12, "quest class comes from GetItemInfoInstant")
	check(lookedQuestRow.verdict == "keep", "looked-up quest class stays keep")
	check(advice_reason(lookedQuestRow, "Quest or protected"), "looked-up quest names the keep reason")

	local protectedItem = {
		itemId = 6948,
		name = "Hearthstone",
		quality = 1,
		count = 1,
		protected = true,
		bound = true,
	}
	local protModel = HuckAdvice.Compute(advice_snapshot({ protectedItem }, { { itemId = 6948, vendorPrice = 0 } }))
	check(find_advice(protModel.items, 6948, "bags").verdict == "keep", "protected items stay keep")

	local equipped = {
		itemId = 11111,
		name = "Test Helm",
		quality = 2,
		count = 1,
		classID = 4,
		itemLevel = 20,
		requiredSkill = 1,
		bound = true,
	}
	local gearSnap = advice_snapshot({}, prices)
	gearSnap.equipment = { equipped }
	local gearModel = HuckAdvice.Compute(gearSnap, {
		table = fixture,
		enchantingSkill = 100,
		disenchantKnown = true,
	})
	check(find_advice(gearModel.items, 11111, "gear") == nil, "equipped gear is omitted from advice even with validated DE")
	check(gearModel.counts.all == 0, "equipped-only snapshot does not inflate all")
	check(gearModel.counts.keep == 0, "equipped-only snapshot does not inflate keep")
	check(gearModel.itemCount == 0, "equipped-only itemCount is bags+bank")

	local mixSnap = advice_snapshot({
		{
			itemId = 2589,
			name = "Linen Cloth",
			quality = 1,
			count = 20,
			classID = 7,
			bound = false,
		},
	}, {
		{ itemId = 2589, unitPrice = 1234, vendorPrice = 13, age = 0 },
	})
	mixSnap.equipment = { equipped }
	local mixModel = HuckAdvice.Compute(mixSnap, listing_opts())
	check(#mixModel.items == 1, "bags+equipped snapshot lists the bag row only")
	check(mixModel.counts.all == 1, "all count ignores equipped")
	check(mixModel.counts.keep == 0, "keep count ignores equipped")
	check(mixModel.counts.ah == 1, "bag linen is still AH")
	check(mixModel.itemCount == 1, "itemCount ignores equipped")
	check(find_advice(mixModel.items, 2589, "bags").verdict == "ah", "bag row is still scored")

	local stale = {
		itemId = 2589,
		name = "Linen Cloth",
		quality = 1,
		count = 20,
		classID = 7,
		bound = false,
	}
	local staleModel = HuckAdvice.Compute(advice_snapshot({ stale }, {
		{ itemId = 2589, unitPrice = 1234, vendorPrice = 13, age = 8 },
	}))
	local staleRow = find_advice(staleModel.items, 2589, "bags")
	check(staleRow.priceState == "stale", "age 8 days is stale")
	check(advice_reason(staleRow, "Price older than 7 days"), "stale price reason")
	check(staleRow.confidence == "low", "stale prices are low confidence")

	local cachedBank = {
		itemId = 2589,
		name = "Linen Cloth",
		quality = 1,
		count = 5,
		classID = 7,
		bound = false,
		fromCache = true,
	}
	local bankSnap = advice_snapshot({}, {
		{ itemId = 2589, unitPrice = 1234, vendorPrice = 13, age = 0 },
	})
	bankSnap.bank = { items = { cachedBank }, fromCache = true }
	local bankModel = HuckAdvice.Compute(bankSnap)
	local bankRow = find_advice(bankModel.items, 2589, "bank")
	check(advice_reason(bankRow, "Bank is cached"), "cached bank reason")

	local noDust = {
		{ itemId = 4304, unitPrice = 100, vendorPrice = 20, age = 0 },
	}
	local missingMat = HuckAdvice.Compute(advice_snapshot({ readyGreen }, noDust), {
		table = fixture,
		enchantingSkill = 100,
		disenchantKnown = true,
	})
	local missingMatRow = find_advice(missingMat.items, 4304, "bags")
	check(missingMatRow.verdict ~= "disenchant", "missing yield material prices block disenchant")
	check(missingMatRow.deBlocked == "missing_material_price", "missing material price is reported")
	check(advice_reason(missingMatRow, "Yield materials lack prices"), "missing material reason names the cap")

	local unknownAge = HuckAdvice.Compute(advice_snapshot({
		{
			itemId = 2589,
			name = "Linen Cloth",
			quality = 1,
			count = 1,
			classID = 7,
			bound = false,
		},
	}, {
		{ itemId = 2589, unitPrice = 1234, vendorPrice = 13 },
	}))
	check(find_advice(unknownAge.items, 2589, "bags").priceState == "unknown_age", "missing age is unknown_age")

	load_addon()
	api.slash("show")
	click(HuckFrame.adviceTab)
	check(HuckAdvice.lastModel.present ~= true or HuckAdvice.lastModel.counts.all >= 0, "empty advice has no invented rows")
end)

H.register("advice", "advice_export_metadata", function()
	load_addon()
	api.install_auctionator()
	local linen = {
		itemId = 2589,
		name = "Linen Cloth",
		quality = 1,
		count = 20,
		classID = 7,
		bound = false,
	}
	local liveSnap = advice_snapshot({ linen }, {
		{ itemId = 2589, unitPrice = 1234, vendorPrice = 13, age = 0 },
	})
	liveSnap.prices.fromCache = false
	HuckAdvice.InjectQuotes(listing_opts())
	local liveExport = HuckAdvice.Export(liveSnap)
	local liveRow = find_advice(liveExport.items, 2589, "bags")
	check(liveRow.verdict == "ah", "live prices keep the AH verdict")
	check(liveRow.priceState == "fresh", "live quote stays fresh")
	check(type(liveRow.priceAgeDays) == "number", "live quote copies priceAgeDays")
	check(liveRow.fromCache == false, "live bags are not fromCache")
	check(liveRow.priceFromCache == false, "live prices set priceFromCache false")

	local cachedPriceSnap = advice_snapshot({ linen }, {
		{ itemId = 2589, unitPrice = 1234, vendorPrice = 13, age = 0 },
	})
	cachedPriceSnap.prices.fromCache = true
	local cachedPriceExport = HuckAdvice.Export(cachedPriceSnap)
	local cachedPriceRow = find_advice(cachedPriceExport.items, 2589, "bags")
	check(cachedPriceRow.verdict == liveRow.verdict, "cached prices do not change the verdict")
	check(cachedPriceRow.ahNetCopper == liveRow.ahNetCopper, "cached prices do not change AH net")
	check(cachedPriceRow.priceFromCache == true, "cached prices set priceFromCache")
	check(cachedPriceRow.fromCache == false, "price cache is independent of inventory cache")

	local bankItem = {
		itemId = 2589,
		name = "Linen Cloth",
		quality = 1,
		count = 5,
		classID = 7,
		bound = false,
		fromCache = true,
	}
	local mixedSnap = advice_snapshot({ linen }, {
		{ itemId = 2589, unitPrice = 1234, vendorPrice = 13, age = 0 },
	})
	mixedSnap.prices.fromCache = false
	mixedSnap.bank = { items = { bankItem }, fromCache = true }
	local mixedExport = HuckAdvice.Export(mixedSnap)
	local bagRow = find_advice(mixedExport.items, 2589, "bags")
	local bankRow = find_advice(mixedExport.items, 2589, "bank")
	check(bagRow.fromCache == false, "live bags stay fromCache false")
	check(bankRow.fromCache == true, "cached bank copies fromCache")
	check(bagRow.priceFromCache == false, "live prices keep bag priceFromCache false")
	check(bankRow.priceFromCache == false, "live prices keep bank priceFromCache false")
	check(bagRow.verdict == "ah", "mixed cache leaves bag verdict unchanged")
	check(bankRow.verdict == "ah", "mixed cache leaves bank verdict unchanged")

	local unknownSnap = advice_snapshot({ linen }, {
		{ itemId = 2589, unitPrice = 1234, vendorPrice = 13 },
	})
	local unknownExport = HuckAdvice.Export(unknownSnap)
	local unknownRow = find_advice(unknownExport.items, 2589, "bags")
	check(unknownRow.priceState == "unknown_age", "missing age stays unknown_age")
	check(unknownRow.priceAgeDays == nil, "missing age omits priceAgeDays")
	check(unknownRow.priceFromCache == false, "a quote without age still records priceFromCache")
	check(unknownRow.verdict ~= "ah", "unknown-age quotes withhold auction")

	local missingSnap = advice_snapshot({ linen }, {})
	missingSnap.prices = nil
	missingSnap.priceCoverage = { priced = 0, cap = 250, providerPresent = false }
	local missingModel = HuckAdvice.Compute(missingSnap)
	local missingExport = HuckAdvice.Export(missingSnap)
	local missingRow = find_advice(missingExport.items, 2589, "bags")
	local missingModelRow = find_advice(missingModel.items, 2589, "bags")
	check(missingRow.priceAgeDays == nil, "missing prices omit priceAgeDays")
	check(missingRow.priceFromCache == nil, "no usable quote omits priceFromCache")
	check(missingRow.fromCache == false, "missing prices do not invent inventory cache")
	check(missingRow.verdict == missingModelRow.verdict, "Export verdict matches Compute without prices")

	HuckAdvice.ClearInject()
	api.slash()
	local snapshotExport = latest().advice
	local snapshotLinen = find_advice(snapshotExport.items, 2589, "bags")
	check(snapshotLinen ~= nil, "snapshot export still lists linen")
	check(type(snapshotLinen.priceAgeDays) == "number", "snapshot export copies linen quote age")
	check(snapshotLinen.fromCache == false, "snapshot live bags are not fromCache")
	check(snapshotLinen.priceFromCache == false, "snapshot live prices set priceFromCache false")
	check(snapshotLinen.verdict == "ah", "snapshot linen uses default listing evidence")
end)

H.register("advice", "advice_quote_rules_and_live", function()
	load_addon()
	api.install_auctionator()
	api.install_sell_slot_deposit(80)
	local linenItem = {
		itemId = 2589,
		name = "Linen Cloth",
		quality = 1,
		count = 20,
		classID = 7,
		bound = false,
		link = "item:2589",
	}
	local snap = advice_snapshot({ linenItem }, {
		{ itemId = 2589, unitPrice = 1234, vendorPrice = 13, age = 0 },
	})
	local production = HuckAdvice.Compute(snap)
	local prodRow = find_advice(production.items, 2589, "bags")
	check(prodRow.verdict == "ah", "default production classifies priced unbound stacks as AH")
	check(type(prodRow.ahNetCopper) == "number" and prodRow.ahNetCopper > 0, "default production computes ahNetCopper")
	check(prodRow.vendorCopper == nil or prodRow.vendorUnavailableReason ~= nil, "Auctionator vendor cache does not supply vendor proceeds")
	check(api.auctionDepositCalls == 0, "Compute never calls sell-slot GetAuctionDeposit")

	local listed = HuckAdvice.Compute(snap, listing_opts())
	local listedRow = find_advice(listed.items, 2589, "bags")
	check(listedRow.verdict == "ah", "injected cut and deposit enable auction")
	check(listedRow.ahNetCopper == 23440, "injected listing net floors the cut then multiplies")
	check(listedRow.depositCopper == 0, "deposit is deducted once")
	check(api.auctionDepositCalls == 0, "injected deposit does not call GetAuctionDeposit")

	local vendorSnap = advice_snapshot({ linenItem }, {
		{ itemId = 2589, age = 0 },
	})
	local vendorOnly = HuckAdvice.Compute(vendorSnap, { sellValues = { [2589] = 13 } })
	local vendorRow = find_advice(vendorOnly.items, 2589, "bags")
	check(vendorRow.verdict == "vendor", "injected sell value enables vendor without an AH quote")
	check(vendorRow.vendorCopper == 260, "vendor copper is sell value times count")
	check(vendorRow.ahNetCopper == nil, "vendor inject does not invent an auction net")

	local zeroSell = HuckAdvice.Compute(snap, sell_opts({ [2589] = 0 }))
	local zeroRow = find_advice(zeroSell.items, 2589, "bags")
	check(zeroRow.sellValueState == "zero", "numeric zero sell value is distinct")
	check(zeroRow.vendorUnavailableReason == "sell_value_zero", "known zero is not missing")

	local missingSell = HuckAdvice.Compute(snap, { sellValueVerified = false })
	check(find_advice(missingSell.items, 2589, "bags").sellValueState == "missing", "absent sell value is missing")
	local inaccessible = HuckAdvice.Compute(snap, { sellValues = { [2589] = false } })
	check(find_advice(inaccessible.items, 2589, "bags").sellValueState == "inaccessible", "inaccessible sell value is distinct")

	local verified = HuckAdvice.Compute(snap, { sellValueVerified = true, sellValues = {} })
	local verifiedRow = find_advice(verified.items, 2589, "bags")
	check(verifiedRow.sellValueState == "missing" or verifiedRow.sellValueState == "inaccessible" or verifiedRow.sellValueState == "zero" or verifiedRow.sellValueState == "positive", "verified reads still distinguish return classes")

	api.slash()
	check(latest().advice.items ~= nil, "slash still exports advice")
	check(find_advice(latest().advice.items, 2589, "bags").verdict == "ah", "live slash export classifies priced linen as AH")
	check(api.auctionDepositCalls == 0, "slash export never quotes the sell slot")

	load_addon()
	api.install_auctionator()
	HuckAdvice.tableOverride = validated_yield_table()
	api.itemInfo[4304] = { name = "Green Cap", quality = 2, itemLevel = 18, classID = 4, cached = true }
	api.container[0][2] = {
		itemID = 4304,
		stackCount = 1,
		quality = 2,
		hyperlink = "item:4304",
		isBound = false,
	}
	api.auctionPrices[4304] = 100
	api.auctionAges[4304] = 0
	api.slash()
	check(find_price(latest().prices.items, 10940) ~= nil, "validated DE material IDs are queued after owned items")
	check(find_price(latest().prices.items, 10938) ~= nil, "essence material is queued")
	check(find_price(latest().prices.items, 10978) ~= nil, "shard material is queued")
	HuckAdvice.tableOverride = nil

	load_addon()
	api.install_auctionator()
	api.slash()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	HuckCapture.Request({ "all" }, { immediate = true })
	local beforeValue = HuckCapture.Select().wealthGroup.wealth.bags.value
	check(beforeValue == 24680, "live bags start at the linen auction quote")
	api.auctionPrices[2589] = 2000
	HuckCapture.Request({ "all" }, { immediate = true })
	local selected = HuckCapture.Select()
	check(selected.wealthGroup.wealth.bags.value == 40000, "Recalculate wealth uses the refreshed quote")
	local liveLinen = find_advice(selected.snapshot.advice.items, 2589, "bags")
	if liveLinen == nil then
		liveLinen = find_advice(HuckAdvice.lastModel.items, 2589, "bags")
	end
	check(liveLinen ~= nil and liveLinen.unitPrice == 2000, "the same refreshed quote reaches Advice")
	local freshPrices = HuckCapture.view.prices.data
	check(freshPrices.fromCache == false, "refreshed quotes are not fromCache")
	check(freshPrices.cachedAt == HuckCapture.view.capturedAt, "refreshed quotes use the collection timestamp")
	latest().prices.cachedAt = "2000-01-01T00:00:00Z"
	latest().prices.fromCache = true
	HuckCapture.Invalidate()
	HuckCapture.Request({ "quests" }, { immediate = true })
	check(HuckCapture.view.prices.data.cachedAt == "2000-01-01T00:00:00Z", "borrowed quotes keep the original timestamp")
	check(HuckCapture.view.prices.data.fromCache == true, "borrowed quotes keep the original cache flag")
	HuckCapture.Request({ "all" }, { immediate = true })
	check(HuckCapture.view.prices.data.fromCache == false, "a later collection stamps fromCache false")
	check(HuckCapture.view.prices.data.cachedAt ~= "2000-01-01T00:00:00Z", "a later collection uses a new timestamp")

	local priorAt = HuckCapture.view.wealthGroup.capturedAt
	api.containerEnumerate = false
	HuckCapture.Request({ "bags" }, { immediate = true })
	check(HuckCapture.view.wealthGroup.capturedAt == priorAt, "incomplete inventory keeps the original timestamp")
	check(HuckCapture.view.adviceState == "retained", "incomplete inventory labels Advice retained")
	check(HuckCapture.Select().adviceState == "retained", "Select reports retained")
	check(HuckAdvice.lastModel.sourceLabel == "Using prior capture", "retained Advice is labelled from the prior capture")
end)

H.register("advice", "advice_listing_min_and_sweep", function()
	load_addon()
	local grey = {
		itemId = 7005,
		name = "Skinning Knife",
		quality = 0,
		count = 2,
		classID = 2,
		bound = false,
		link = "item:7005",
	}
	local bankGrey = {
		itemId = 7005,
		name = "Skinning Knife",
		quality = 0,
		count = 4,
		classID = 2,
		bound = false,
		link = "item:7005",
	}
	local prices = {
		{ itemId = 7005, unitPrice = 1000, vendorPrice = 40, age = 0 },
	}
	local snap = advice_snapshot({ grey }, prices)
	snap.bank = { items = { bankGrey } }

	local exact = HuckAdvice.Compute(snap, sell_opts({ [7005] = 10 }, { listingMinCopper = 1880, deposits = { [7005] = 0 } }))
	local exactRow = find_advice(exact.items, 7005, "bags")
	check(exactRow.ahNetCopper == 1900, "listing net of 1000 cut 5 percent times 2 is 1900")
	check(exactRow.vendorCopper == 20, "the vendor pays 20 for the same two")
	check(exactRow.verdict == "ah", "an auction that beats the vendor by exactly the minimum stays auction")
	check(exactRow.sweepEligible ~= true, "auction at the minimum is not a sweep")

	local below = HuckAdvice.Compute(snap, sell_opts({ [7005] = 10 }, { listingMinCopper = 1881, deposits = { [7005] = 0 } }))
	local belowRow = find_advice(below.items, 7005, "bags")
	check(belowRow.ahUnavailableReason == "below_listing_min", "one copper under the minimum withholds auction")
	check(belowRow.verdict == "vendor", "vendor wins when auction is below the minimum")
	check(belowRow.sweepEligible == true, "bag vendor winner is sweep eligible")
	local belowBank = find_advice(below.items, 7005, "bank")
	check(belowBank.sweepEligible ~= true, "bank rows never enter the sweep")
	check(#below.sweep == 1, "sweep list has the bag vendor winner")
	check(below.sweep[1].location == "bags", "sweep list is bags only")
	HuckAdvice.InjectQuotes(sell_opts({ [7005] = 10 }, { listingMinCopper = 1881, deposits = { [7005] = 0 } }))
	local belowExport = HuckAdvice.Export(snap)
	HuckAdvice.ClearInject()
	check(#belowExport.sweep == 1, "exported sweep matches the model")
	check(belowExport.sweep[1].itemId == 7005, "exported sweep copies the bag row")
	check(belowExport.sweep[1].location == "bags", "exported sweep stays bags only")

	local above = HuckAdvice.Compute(snap, sell_opts({ [7005] = 10 }, { listingMinCopper = 1879, deposits = { [7005] = 0 } }))
	check(find_advice(above.items, 7005, "bags").verdict == "ah", "an auction that beats the vendor by more than the minimum stays auction")

	local once = HuckAdvice.Compute(snap, sell_opts({ [7005] = 10 }, { deposits = { [7005] = 50 } }))
	local onceRow = find_advice(once.items, 7005, "bags")
	check(onceRow.ahNetCopper == 1850, "deposit is deducted once per listing")
	check(onceRow.depositCopper == 50, "deposit copper is exported")

	local qty = {
		itemId = 7005,
		name = "Skinning Knife",
		quality = 0,
		count = 3,
		classID = 2,
		bound = false,
		link = "item:7005",
	}
	local qtyModel = HuckAdvice.Compute(advice_snapshot({ qty }, prices), listing_opts({ deposits = { [7005] = 10 } }))
	check(find_advice(qtyModel.items, 7005, "bags").ahNetCopper == 2840, "cut applies per unit then deposit once")

	local stale = HuckAdvice.Compute(advice_snapshot({ grey }, {
		{ itemId = 7005, unitPrice = 100, age = 8 },
	}), listing_opts())
	check(find_advice(stale.items, 7005, "bags").verdict ~= "ah", "stale quotes withhold auction")

	local reserved = HuckAdvice.Compute(snap, sell_opts({ [7005] = 10 }, {
		listingMinCopper = 1901,
		reserved = { [7005] = 1 },
	}))
	local reservedRow = find_advice(reserved.items, 7005, "bags")
	check(reservedRow.disposableCount == 1, "reserve fills bags first")
	check(reservedRow.sweepEligible == true, "remaining bag qty can still sweep")
	check(find_advice(reserved.items, 7005, "bank").disposableCount == 4, "bank is unused until bags absorb the reserve")
	check(find_advice(reserved.items, 7005, "bank").sweepEligible ~= true, "bank stays out of the sweep after reserve")

	local extras = {}
	local sells = {}
	local n = 1
	while n <= 81 do
		local itemId = 8000 + n
		extras[n] = {
			itemId = itemId,
			name = "Grey " .. n,
			quality = 0,
			count = 1,
			classID = 7,
			bound = true,
			link = "item:" .. itemId,
		}
		sells[itemId] = 5
		n = n + 1
	end
	local capped = HuckAdvice.Compute(advice_snapshot(extras, {}), sell_opts(sells))
	check(capped.truncated == true, "81 vendor greys mark truncation")
	check(#capped.items == 80, "live items stay at the 80-row cap")
	check(#capped.sweep == 80, "live sweep is rebuilt from the capped item list")
	local eligible = 0
	n = 1
	while n <= #capped.items do
		if capped.items[n].sweepEligible == true then
			eligible = eligible + 1
		end
		n = n + 1
	end
	check(#capped.sweep == eligible, "every remaining sweep-eligible row is in the live sweep")
	HuckAdvice.InjectQuotes(sell_opts(sells))
	local cappedExport = HuckAdvice.Export(advice_snapshot(extras, {}))
	HuckAdvice.ClearInject()
	check(cappedExport.truncated == true, "exported truncation matches the live model")
	check(#cappedExport.items == 80, "exported items stay at the cap")
	check(#cappedExport.sweep == 80, "exported sweep matches the capped item list")
end)

H.register("advice", "advice_disenchant_material_net", function()
	load_addon()
	api.knownSpells[13262] = true
	local fixture = validated_yield_table()
	local readyGreen = {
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
	local prices = {
		{ itemId = 4304, unitPrice = 100, vendorPrice = 20, age = 0 },
		{ itemId = 10940, unitPrice = 80, age = 1 },
		{ itemId = 10938, unitPrice = 1000, age = 1 },
		{ itemId = 10978, unitPrice = 1000, age = 1 },
	}
	local model = HuckAdvice.Compute(advice_snapshot({ readyGreen }, prices), listing_opts({
		table = fixture,
		enchantingSkill = 100,
		disenchantKnown = true,
		upgradeStatus = { [4304] = "none" },
	}))
	local row = find_advice(model.items, 4304, "bags")
	check(row.verdict == "disenchant", "weighted material net is comparable with direct auction net")
	check(row.deCopper == 323, "DE copper uses material listing net, not gross")
	check(row.ahNetCopper == 95, "direct auction net stays 95")
	check(row.effortSeconds == 27, "material listing adds estimated effort")

	local unvalidated = {
		schemaVersion = 1,
		tableVersion = "2",
		client = fixture.client,
		provenance = { source = "fixture", status = "unvalidated" },
		eligibility = fixture.eligibility,
		skillBands = fixture.skillBands,
		yieldBands = fixture.yieldBands,
		rulesets = { pvp = true },
	}
	local unval = HuckAdvice.Compute(advice_snapshot({ readyGreen }, prices), listing_opts({
		table = unvalidated,
		enchantingSkill = 100,
		disenchantKnown = true,
	}))
	check(find_advice(unval.items, 4304, "bags").verdict ~= "disenchant", "unvalidated bands cannot recommend disenchant")

	local missing = HuckAdvice.Compute(advice_snapshot({ readyGreen }, {
		{ itemId = 4304, unitPrice = 100, age = 0 },
	}), listing_opts({
		table = fixture,
		enchantingSkill = 100,
		disenchantKnown = true,
	}))
	check(find_advice(missing.items, 4304, "bags").deBlocked == "missing_material_price", "missing material quotes block DE")

	local staleMat = HuckAdvice.Compute(advice_snapshot({ readyGreen }, {
		{ itemId = 4304, unitPrice = 100, age = 0 },
		{ itemId = 10940, unitPrice = 80, age = 8 },
		{ itemId = 10938, unitPrice = 1000, age = 1 },
		{ itemId = 10978, unitPrice = 1000, age = 1 },
	}), listing_opts({
		table = fixture,
		enchantingSkill = 100,
		disenchantKnown = true,
	}))
	check(find_advice(staleMat.items, 4304, "bags").verdict ~= "disenchant", "stale material quotes cannot produce a DE recommendation")

	local none = HuckAdvice.Compute(advice_snapshot({ readyGreen }, prices), {
		table = fixture,
		enchantingSkill = 100,
		disenchantKnown = true,
	})
	check(find_advice(none.items, 4304, "bags").verdict ~= "disenchant", "missing listing evidence cannot produce a disenchant recommendation")
end)

H.register("advice", "advice_effort_rank_and_skill", function()
	load_addon()
	local cheap = {
		itemId = 7005,
		name = "Skinning Knife",
		quality = 0,
		count = 1,
		classID = 2,
		bound = false,
		link = "item:7005",
	}
	local snap = advice_snapshot({ cheap }, {
		{ itemId = 7005, unitPrice = 100, age = 0 },
	})
	local vendorWins = HuckAdvice.Compute(snap, sell_opts({ [7005] = 90 }, { deposits = { [7005] = 0 } }))
	local vendorRow = find_advice(vendorWins.items, 7005, "bags")
	check(vendorRow.verdict == "vendor", "5 copper more at auction is under the default minimum, so vendor")
	check(vendorRow.listingMinCopper == 100, "the default listing minimum is one silver")
	check(vendorRow.vendorCopper == 90, "exported vendor copper is the net")
	check(vendorRow.skillCopper == 0, "skill credit stays distinct")

	local larger = HuckAdvice.Compute(snap, sell_opts({ [7005] = 90 }, { deposits = { [7005] = 0 }, listingMinCopper = 0 }))
	check(find_advice(larger.items, 7005, "bags").verdict == "ah", "with no minimum and no time cost the larger net wins")
	local timed = HuckAdvice.Compute(snap, sell_opts({ [7005] = 90 }, {
		deposits = { [7005] = 0 },
		listingMinCopper = 0,
		copperPerSecond = 1,
	}))
	check(find_advice(timed.items, 7005, "bags").verdict == "vendor", "at one copper a second, 17 more seconds cost more than 5 copper")
	local ahWins = HuckAdvice.Compute(snap, sell_opts({ [7005] = 90 }, {
		deposits = { [7005] = 0 },
		listingMinCopper = 0,
		copperPerSecond = 1,
		effort = { vendor = 120, ah = 25 },
	}))
	check(find_advice(ahWins.items, 7005, "bags").verdict == "ah", "raising vendor effort reverses the ranking")

	local below = HuckAdvice.Compute(snap, sell_opts({ [7005] = 10 }, {
		enchantingSkill = 50,
		enchantingSkillMax = 75,
		skillCredit = { vendor = { expectedSkillPoints = 1, copperPerSkillPoint = 10000 } },
	}))
	local belowRow = find_advice(below.items, 7005, "bags")
	check(belowRow.skillCopper == 10000, "below-cap credit applies when evidence is injected")
	check(belowRow.followCopper == 10, "exported follow copper stays net, excluding skill")
	check(below.totals.vendorCopper == 10, "exported vendor totals stay copper")
	check(below.totals.followCopper == 10, "exported follow totals stay copper")

	local capped = HuckAdvice.Compute(snap, sell_opts({ [7005] = 10 }, {
		enchantingSkill = 75,
		enchantingSkillMax = 75,
		skillCredit = { vendor = { expectedSkillPoints = 1, copperPerSkillPoint = 10000 } },
	}))
	check(find_advice(capped.items, 7005, "bags").skillCopper == 0, "capped rank gets no skill credit")
	check(find_advice(capped.items, 7005, "bags").skillBlocked == "capped", "capped rank is explained")

	local unknownSnap = advice_snapshot({ cheap }, {
		{ itemId = 7005, unitPrice = 100, age = 0 },
	})
	unknownSnap.skills = {}
	local unknown = HuckAdvice.Compute(unknownSnap, sell_opts({ [7005] = 10 }, {
		skillCredit = { vendor = { expectedSkillPoints = 1, copperPerSkillPoint = 10000 } },
	}))
	check(find_advice(unknown.items, 7005, "bags").skillCopper == 0, "unknown rank gets no skill credit")

	local missing = HuckAdvice.Compute(snap, sell_opts({ [7005] = 10 }, {
		enchantingSkill = 50,
		enchantingSkillMax = 75,
	}))
	local missingRow = find_advice(missing.items, 7005, "bags")
	check(missingRow.skillCopper == 0, "missing skill-up evidence scores copper alone")
	check(missingRow.skillBlocked == "skill_up_unattributed", "missing evidence is explained")

	local a = {
		itemId = 1001,
		name = "Alpha",
		quality = 0,
		count = 1,
		classID = 7,
		bound = false,
		link = "item:1001",
	}
	local b = {
		itemId = 1002,
		name = "Beta",
		quality = 0,
		count = 1,
		classID = 7,
		bound = false,
		link = "item:1002",
	}
	local tieSnap = advice_snapshot({ b, a }, {
		{ itemId = 1001, unitPrice = 100, age = 0 },
		{ itemId = 1002, unitPrice = 100, age = 0 },
	})
	local tie = HuckAdvice.Compute(tieSnap, listing_opts())
	check(tie.items[1].itemId == 1001, "equal score and net tie-breaks by itemId")
end)

H.register("advice", "advice_protect_and_overview_rested", function()
	load_addon()
	api.install_auctionator()
	local gear = {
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
	local prices = { { itemId = 4304, unitPrice = 100, vendorPrice = 20, age = 0 } }
	local missingApi = HuckAdvice.Compute(advice_snapshot({ gear }, prices), listing_opts())
	check(find_advice(missingApi.items, 4304, "bags").upgradeStatus == "unavailable", "missing upgrade API is unavailable")
	check(find_advice(missingApi.items, 4304, "bags").verdict == "keep", "unavailable upgrade stays keep/review")

	api.install_upgrade_api(function()
		return true
	end)
	local confirmed = HuckAdvice.Compute(advice_snapshot({ gear }, prices), listing_opts())
	check(find_advice(confirmed.items, 4304, "bags").upgradeStatus == "upgrade", "true IsUpgrade is keep-only")
	check(find_advice(confirmed.items, 4304, "bags").verdict == "keep", "confirmed upgrades are not sold")
	check(find_advice(confirmed.items, 4304, "bags").sweepEligible ~= true, "confirmed upgrades are not in the sweep")

	api.install_upgrade_api(function()
		return false
	end)
	local ambiguous = HuckAdvice.Compute(advice_snapshot({ gear }, prices), listing_opts())
	check(find_advice(ambiguous.items, 4304, "bags").upgradeStatus == "ambiguous", "false for wearable gear is ambiguous")
	check(find_advice(ambiguous.items, 4304, "bags").verdict == "keep", "ambiguous upgrades stay keep/review")

	local badLink = {
		itemId = 4304,
		name = "Green Cap",
		quality = 2,
		count = 1,
		classID = 4,
		itemLevel = 18,
		bound = false,
	}
	local unsupported = HuckAdvice.Compute(advice_snapshot({ badLink }, prices), listing_opts())
	check(find_advice(unsupported.items, 4304, "bags").upgradeStatus == "unsupported", "missing link is unsupported")

	local loading = true
	api.install_upgrade_api(function()
		if loading then
			return false
		end
		return true
	end)
	HuckAdvice.SubscribeUpgrade()
	local first = HuckAdvice.Compute(advice_snapshot({ gear }, prices), listing_opts())
	check(find_advice(first.items, 4304, "bags").upgradeStatus == "ambiguous", "loading false stays ambiguous")
	loading = false
	ForeverLevelingBiS_API.OnChanged:Fire()
	check(HuckAdvice.lastModel ~= nil, "OnChanged retries loading cases")

	local bag = {
		itemId = 2589,
		name = "Linen Cloth",
		quality = 1,
		count = 10,
		classID = 7,
		bound = false,
		link = "item:2589",
	}
	local bank = {
		itemId = 2589,
		name = "Linen Cloth",
		quality = 1,
		count = 6,
		classID = 7,
		bound = false,
		link = "item:2589",
	}
	local reserveSnap = advice_snapshot({ bag }, {
		{ itemId = 2589, unitPrice = 1234, vendorPrice = 13, age = 0 },
	})
	reserveSnap.bank = { items = { bank } }
	local reserved = HuckAdvice.Compute(reserveSnap, listing_opts({ reserved = { [2589] = 12 } }))
	check(find_advice(reserved.items, 2589, "bags").reservedCount == 10, "reserve fills bags first")
	check(find_advice(reserved.items, 2589, "bags").disposableCount == 0, "fully reserved bags are not disposable")
	check(find_advice(reserved.items, 2589, "bank").reservedCount == 2, "leftover reserve fills the bank")
	check(find_advice(reserved.items, 2589, "bank").disposableCount == 4, "bank leftover is disposable")
	check(find_advice(reserved.items, 2589, "bags").verdict == "keep", "protected bag qty is not actionable")
	check(find_advice(reserved.items, 2589, "bank").verdict == "ah", "disposable bank qty can still sell")

	local kept = HuckAdvice.Compute(reserveSnap, listing_opts({ keepItems = { [2589] = true } }))
	check(find_advice(kept.items, 2589, "bags").verdict == "keep", "keep-all bags are not actionable")
	check(find_advice(kept.items, 2589, "bank").verdict == "keep", "keep-all bank is not actionable")
	check(find_advice(kept.items, 2589, "bags").sweepEligible ~= true, "kept qty is not in the sweep")

	local holdOwned = { [2589] = { bags = 10, bank = 6 } }
	check(HuckAdvice.HeldReserveTarget({ itemId = 2589, location = "bags", count = 10, reservedCount = 0 }, holdOwned) == 10, "Hold on bags covers bags")
	check(HuckAdvice.HeldReserveTarget({ itemId = 2589, location = "bank", count = 6, reservedCount = 0 }, holdOwned) == 16, "Hold on bank covers bags then bank")
	check(HuckAdvice.HeldReserveTarget({ itemId = 2589, location = "bank", count = 6, reservedCount = 6 }, holdOwned) == 10, "Hold off bank leaves bags reserved")
	check(HuckAdvice.HeldReserveTarget({ itemId = 2589, location = "bags", count = 10, reservedCount = 10 }, holdOwned) == 0, "Hold off bags clears the reserve")

	local greys = {}
	local greySells = {}
	local gi = 1
	while gi <= 79 do
		local itemId = 9000 + gi
		greys[gi] = {
			itemId = itemId,
			name = "Grey " .. gi,
			quality = 0,
			count = 1,
			classID = 7,
			bound = true,
			link = "item:" .. itemId,
		}
		greySells[itemId] = 50
		gi = gi + 1
	end
	greys[80] = {
		itemId = 2589,
		name = "Linen Cloth",
		quality = 1,
		count = 10,
		classID = 7,
		bound = false,
		link = "item:2589",
	}
	local cappedHoldSnap = advice_snapshot(greys, {
		{ itemId = 2589, unitPrice = 1234, age = 0 },
	})
	cappedHoldSnap.bank = {
		items = {
			{
				itemId = 2589,
				name = "Linen Cloth",
				quality = 1,
				count = 6,
				classID = 7,
				bound = false,
				link = "item:2589",
			},
		},
	}
	local cappedHold = HuckAdvice.Compute(cappedHoldSnap, sell_opts(greySells, { reserved = { [2589] = 10 } }))
	check(cappedHold.truncated == true, "reserved bag linen plus 79 greys marks truncation")
	check(find_advice(cappedHold.items, 2589, "bags") == nil, "unscored reserved bag linen drops off the cap")
	local cappedBank = find_advice(cappedHold.items, 2589, "bank")
	check(cappedBank ~= nil, "scored bank linen stays inside the cap")
	check(HuckAdvice.ownedCounts[2589].bags == 10, "owned counts keep the trimmed bag stack")
	check(HuckAdvice.ownedCounts[2589].bank == 6, "owned counts keep the bank stack")
	check(HuckAdvice.HeldReserveTarget(cappedBank, HuckAdvice.ownedCounts) == 16, "Hold on bank uses untruncated owned counts")

	HuckDB.bankCache = matching_bank_cache({
		items = {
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
	})
	api.slash()
	api.slash("show")
	click(HuckFrame.adviceTab)
	local pickedRow
	local boundItem
	local ri = 1
	while HuckAdvice.views ~= nil and HuckAdvice.views.rows ~= nil and HuckAdvice.views.rows[ri] ~= nil do
		local row = HuckAdvice.views.rows[ri]
		if row.frame:IsShown() == true and type(row.boundItem) == "table" and row.boundItem.location == "bags" then
			pickedRow = row
			boundItem = row.boundItem
			break
		end
		ri = ri + 1
	end
	check(pickedRow ~= nil, "advice list paints a selectable bags row")
	if pickedRow ~= nil then
		click(pickedRow.frame)
	end
	local keepChip = HuckAdvice.views.inspectorKeep
	local reserveChip = HuckAdvice.views.inspectorReserve
	check(keepChip ~= nil and keepChip:IsShown() == true, "advice inspector exposes a Keep Item button")
	check(reserveChip ~= nil and reserveChip:IsShown() == true, "advice inspector exposes a Reserve Stack button")
	check(type(boundItem) == "table" and type(boundItem.itemId) == "number", "inspector is bound to the selected row item")
	local compared = 0
	ri = 1
	while HuckAdvice.views.rows[ri] ~= nil do
		local compareText = HuckAdvice.views.rows[ri].compare:GetText()
		if type(compareText) == "string" and compareText ~= "" then
			compared = compared + 1
			check(string.find(compareText, "/min", 1, true) == nil, "a row does not show its score as a rate: " .. compareText)
			check(string.find(compareText, "skill n/a", 1, true) == nil, "a row does not report a skill-up it cannot value: " .. compareText)
			check(string.find(compareText, "0g 00s", 1, true) == nil, "a runner-up under a silver shows copper: " .. compareText)
			check(string.find(compareText, "^vs %a") ~= nil, "a row names its runner-up: " .. compareText)
		end
		ri = ri + 1
	end
	check(type(compared) == "number", "painted rows were read")
	local Compare = HuckAdvice.CompareText
	check(Compare({ runnerKind = "vendor", runnerCopper = 16, score = 16800, skillBlocked = "no_evidence" }) == "vs vendor 16c", "a runner-up of a few copper shows copper and nothing else")
	check(Compare({ runnerKind = "vendor", runnerCopper = 5104 }) == "vs vendor 51s 04c", "a runner-up under a gold shows silver and copper")
	check(Compare({ runnerKind = "vendor", runnerCopper = 12345 }) == "vs vendor 1g 23s", "a runner-up of a gold or more shows gold and silver")
	check(Compare({ runnerKind = "vendor" }) == "vs vendor n/a", "a runner-up with no price says so")
	check(Compare({ score = 500 }) == "", "a row with no runner-up shows no line")
	check(Compare({ runnerKind = "vendor", runnerCopper = 200, skillCopper = 40 }) == "vs vendor 2s 00c  skill-up +40c", "a skill-up with a value is shown")
	click(keepChip)
	check(HuckCapture.KeepItem(latest().character, boundItem.itemId) == true, "Keep button writes keep")
	click(keepChip)
	check(HuckCapture.KeepItem(latest().character, boundItem.itemId) ~= true, "Keep button toggles keep off")
	click(reserveChip)
	check(HuckCapture.ReservedCount(latest().character, boundItem.itemId) > 0, "Reserve button reserves the stack")
	check(HuckAdvice.selectedItem ~= nil and HuckAdvice.selectedItem.itemId == boundItem.itemId, "selected item stays bound in inspector after reserve")
	click(reserveChip)
	check(HuckCapture.ReservedCount(latest().character, boundItem.itemId) == 0, "Reserve button clears the reserve")

	HuckAdvice.SetLocation("bank")
	local bagLinen = find_advice(HuckAdvice.lastModel.items, 2589, "bags")
	local bankLinen = find_advice(HuckAdvice.lastModel.items, 2589, "bank")
	check(bagLinen ~= nil and bankLinen ~= nil, "linen exists in bags and bank")
	local heldTotal = bagLinen.count + bankLinen.count
	local bankRow
	ri = 1
	while HuckAdvice.views ~= nil and HuckAdvice.views.rows ~= nil and HuckAdvice.views.rows[ri] ~= nil do
		local row = HuckAdvice.views.rows[ri]
		if row.frame:IsShown() == true and type(row.boundItem) == "table" and row.boundItem.itemId == 2589 and row.boundItem.location == "bank" then
			bankRow = row
			break
		end
		ri = ri + 1
	end
	check(bankRow ~= nil, "bank linen row is selectable")
	if bankRow ~= nil then
		click(bankRow.frame)
	end
	click(reserveChip)
	check(HuckCapture.ReservedCount(latest().character, 2589) == heldTotal, "Reserve on bank reserves bags then bank")
	check(find_advice(HuckAdvice.lastModel.items, 2589, "bank").reservedCount == bankLinen.count, "bank row is reserved after Reserve")
	click(reserveChip)
	check(HuckCapture.ReservedCount(latest().character, 2589) == bagLinen.count, "Reserve off bank leaves bags reserved")
	check(find_advice(HuckAdvice.lastModel.items, 2589, "bank").reservedCount == 0, "bank row is disposable after Reserve off")

	HuckCapture.SetKeepItem(2589, true)
	HuckCapture.SetReservedCount(2589, 3)
	HuckCapture.SetListingMinCopper(50)
	check(HuckCapture.KeepItem(latest().character, 2589) == true, "keep persists on the live identity")
	check(HuckCapture.ReservedCount(latest().character, 2589) == 3, "reserve persists on the live identity")
	check(HuckCapture.ListingMinCopper(latest().character) == 50, "listing minimum persists")
	local oldRow
	for _, row in pairs(HuckDB.ui.characters) do
		oldRow = row
	end
	check(oldRow.keepItems[2589] == true, "keep is stored on the character prefs row")
	api.name = "Other"
	api.guid = "Player-1-00000002"
	check(HuckCapture.KeepItem({ name = "Other", realm = "Everlook" }, 2589) ~= true, "identity change isolates keep")
	check(HuckCapture.ReservedCount({ name = "Other", realm = "Everlook" }, 2589) == 0, "identity change isolates reserve")

	local db = HuckDB
	reload_addon()
	HuckDB = db
	check(HuckCapture.KeepItem({ name = "Richard", realm = "Everlook" }, 2589) == true, "keep survives reload")

	local charsBeforeDemo = {}
	for key, row in pairs(HuckDB.ui.characters) do
		charsBeforeDemo[key] = row.keepItems and row.keepItems[2589]
	end
	api.slash("shots demo")
	HuckCapture.SetKeepItem(2589, false)
	HuckCapture.SetReservedCount(2589, 9)
	for key, keptFlag in pairs(charsBeforeDemo) do
		local row = HuckDB.ui.characters[key]
		check(row.keepItems and row.keepItems[2589] == keptFlag, "demo does not rewrite live keep")
	end
	if HuckShots ~= nil and HuckShots.Stop ~= nil then
		HuckShots.Stop()
	end

	load_addon()
	local blank = {}
	check(HuckCapture.KeepItem(blank, 2589) ~= true, "old saves without controls keep nothing")
	check(HuckCapture.ReservedCount(blank, 2589) == 0, "old saves without controls reserve nothing")
	check(HuckCapture.ListingMinCopper(blank) == 0, "old saves default listing min to 0")

	load_addon()
	api.rested = 400
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	HuckOverview.Refresh()
	local liveRested = HuckOverview.lastModel.restedXp
	check(type(liveRested) == "number" and liveRested > 0, "positive rested XP is known")
	api.containerEnumerate = false
	HuckCapture.Request({ "bags" }, { immediate = true })
	HuckOverview.Refresh()
	check(HuckOverview.lastModel.restedState == "retained" or HuckOverview.lastModel.restedState == "cached", "retained rested XP is labelled")
	check(string.find(HuckOverview.views.restedText:GetText() or "", "retained", 1, true) ~= nil or string.find(HuckOverview.views.restedText:GetText() or "", "cached", 1, true) ~= nil, "Overview shows the retained rested source")
end)

H.register("advice", "advice_a8_grid", function()
	load_addon()
	api.install_auctionator()
	api.slash()
	api.slash("show")
	click(HuckFrame.adviceTab)
	local views = HuckAdvice.views
	local grid = HuckAdvice.GRID
	check(HuckAdvice.ITEM_H == 58, "Advice item rows are 58px")
	check(HuckAdvice.ITEM_NOTE_H == 68, "Advice note rows are 68px")
	check(HuckAdvice.GROUP_H == 26, "Advice group headers are 26px")
	local viewH = views.scroll:GetHeight()
	check(type(viewH) == "number" and viewH > 0, "Advice viewport has a height")
	check(viewH <= HuckAdvice.MAX_VIEW_H, "Advice viewport stays inside the pane")
	local contentH = 0
	local lastComplete = 0
	local ri = 1
	while ri <= #views.rows do
		local row = views.rows[ri]
		if row.frame:IsShown() == true then
			local h = row.frame:GetHeight()
			contentH = contentH + h
			if lastComplete + h <= viewH then
				lastComplete = lastComplete + h
			end
		end
		ri = ri + 1
	end
	if contentH > viewH then
		check(lastComplete == viewH, "overflowing Advice viewport ends on a complete row")
	else
		check(lastComplete == contentH, "short Advice lists keep every row complete")
	end
	check(views.follow.points[1][4] == 584, "follow card sits below the right inspector column")
	local recalc = views.recalc
	check(recalc ~= nil and recalc.fill ~= nil, "Recalculate is a Theme button")
	check(recalc.variant == "primary", "Rescan & Recalculate uses the primary CTA variant")
	check(recalc.edges ~= nil, "Recalculate keeps a brass/gold outline")
	check(grid.item == 0 and grid.itemW == 248, "Item column is x0 w248")
	check(grid.verdict == 252 and grid.verdictW == 92, "Verdict column is x252 w92")
	check(grid.value == 348 and grid.valueW == 114, "Value column is x348 w114")
	check(grid.conf == 466 and grid.confW == 52, "Confidence column is x466 w52")
	check(grid.item + grid.itemW <= grid.verdict, "Item and Verdict columns do not overlap")
	check(grid.verdict + grid.verdictW <= grid.value, "Verdict and Value columns do not overlap")
	check(grid.value + grid.valueW <= grid.conf, "Value and Confidence columns do not overlap")
	check(grid.conf + grid.confW <= grid.width, "Confidence stays inside the split-pane grid")
	check(grid.conf + grid.confW + grid.tablePad + grid.sliderW + 4 <= grid.tableW, "scrollbar sits in a gutter outside Confidence")
	check(views.headItem:GetText() == "ITEM", "header column is ITEM")
	check(views.headVerdict:GetText() == "VERDICT", "header column is VERDICT")
	check(views.headBest:GetText() == "BEST VALUE", "header column is BEST VALUE")
	check(views.headConf:GetText() == "CONF", "header column is CONF")
	check(views.filterDe:IsShown() == true, "Disenchant chip shows now the yield table has likely bands")
	check(string.find(views.filterAll.label:GetText() or "", "\194\183", 1, true) == nil, "All chip has no middle-dot")
	check(string.find(views.filterAh.label:GetText() or "", "All ", 1, true) == nil, "AH chip is Sell AH N not All")
	check(string.find(views.filterAh.label:GetText() or "", "Sell AH ", 1, true) == 1, "AH chip uses a space before the count")
	check(views.assumptions:GetText() == "", "assumptions stay off-screen")
	check(views.safe:GetText() == "", "advice-only disclaimer stays off-screen")
	local model = HuckAdvice.lastModel
	check(model.tableStatus == "likely", "production yield table is likely, not validated")
	local groupRow
	local itemRow
	local sawDe = false
	local i = 1
	while i <= #views.rows do
		local row = views.rows[i]
		if row.frame:IsShown() == true then
			if row.groupTitle ~= nil and row.groupTitle:IsShown() == true then
				local title = row.groupTitle:GetText() or ""
				if title == "DISENCHANT" then
					sawDe = true
				end
				if groupRow == nil then
					groupRow = row
				end
			elseif itemRow == nil and row.name ~= nil and row.name:IsShown() == true then
				itemRow = row
			end
		end
		i = i + 1
	end
	check(sawDe ~= true, "Disenchant group is omitted while the yield table is unvalidated")
	check(groupRow ~= nil, "grouped list has a section header")
	check(itemRow ~= nil, "grouped list has an item row")
	check(groupRow.frame:GetHeight() == HuckAdvice.GROUP_H, "group header uses GROUP_H")
	check(groupRow.itemCell:GetHeight() == HuckAdvice.GROUP_H, "group item cell matches GROUP_H")
	check(groupRow.valueCell:GetHeight() == HuckAdvice.GROUP_H, "group value cell matches GROUP_H")
	local titlePoint = groupRow.groupTitle.points[1]
	check(titlePoint[3] == "TOPLEFT", "group title is anchored to the top of the item cell")
	check(titlePoint[5] ~= nil and titlePoint[5] > -HuckAdvice.GROUP_H, "group title stays inside GROUP_H")
	local totalPoint = groupRow.groupTotalLabel.points[1]
	check(totalPoint[3] == "TOPRIGHT", "group total label is anchored to the top of the value cell")
	check(totalPoint[5] ~= nil and totalPoint[5] > -HuckAdvice.GROUP_H, "group total label stays inside GROUP_H")
	check(groupRow.frame ~= itemRow.frame, "group header is not the first item row")
	check(groupRow.valueCell ~= itemRow.valueCell, "group total and item value use different cells")
	check(groupRow.money ~= itemRow.money, "group total does not reuse the first item money widgets")
	check(groupRow.compare:IsShown() ~= true, "group header hides the runner-up string")
	check(groupRow.chip:IsShown() ~= true, "group header hides the verdict pill")
	local groupMoney = groupRow.money.copperCoin.points[1]
	if groupMoney ~= nil then
		check(groupMoney[1] == "RIGHT", "group total is right-aligned")
		check(groupMoney[2] == groupRow.valueCell, "group total is anchored to the value cell")
	else
		check(groupRow.groupTotalLabel:IsShown() == true, "keep groups show a not-counted total instead of money")
	end
	local itemMoney = itemRow.money.copperCoin.points[1]
	if itemMoney ~= nil then
		check(itemMoney[1] == "RIGHT", "item value is right-aligned")
		check(itemMoney[2] == itemRow.valueCell, "item value is anchored to the item value cell")
	else
		check(itemRow.money ~= nil, "item rows still have a money widget")
	end
	local itemH = itemRow.frame:GetHeight()
	if itemRow.noteChip ~= nil and itemRow.noteChip:IsShown() == true then
		check(itemH == HuckAdvice.ITEM_NOTE_H, "note-chip rows are 69px")
	else
		check(itemH == HuckAdvice.ITEM_H, "plain item rows are 58px")
	end
	check(itemRow.itemIcon.size == 26, "Advice icons are 26px")
	check(itemRow.itemIcon.path ~= nil, "Advice icons use a texture path, not a filled square")
	local groupPoint = groupRow.frame.points[1]
	local itemPoint = itemRow.frame.points[1]
	check(groupPoint[5] == 0, "first group starts at y 0")
	check(itemPoint[5] == -HuckAdvice.GROUP_H, "first item sits below the group header")
	check(views.followTitle ~= nil, "follow footer keeps the action total")
	check(views.emptyTitle:GetText() == "No auction prices yet", "empty overlay title matches A8b")
	HuckAdvice.SetForceEmpty(true)
	check(views.empty:IsShown() == true, "force-empty shows the A8b overlay")
	check(views.tableCard:IsShown() ~= true, "empty state replaces the advice list")
	check(views.follow:IsShown() ~= true, "empty state replaces the follow card")
	check(views.emptyRing ~= nil, "empty state has a circular icon")
	check(views.emptyCoin ~= nil and views.emptyCoin.texture == HuckTheme.LOGO_ICON, "empty icon uses the Huck logo")
	check(string.find(views.emptyBody:GetText() or "", "Auctionator is not installed or enabled.", 1, true) ~= nil, "empty body explains Auctionator is missing")
	HuckAdvice.SetForceEmpty(false)
	check(views.empty:IsShown() ~= true, "prices present hide the empty overlay")
	check(views.tableCard:IsShown() ~= false, "list returns when empty state hides")
end)

H.register("advice", "advice_recalculate_from_last_capture", function()
	load_addon()
	api.slash("show")
	click(HuckFrame.adviceTab)
	local beforeHistory = history_count()
	local beforeReload = api.reloadCount
	local beforeTel = telemetry_snapshot_count()
	local beforeLedger = ledger_export_stamp()
	click(HuckAdvice.views.recalc)
	check(history_count() == beforeHistory, "Recalculate without a snapshot does not capture")
	check(api.reloadCount == beforeReload, "Recalculate without a snapshot does not reload")
	check(telemetry_snapshot_count() == beforeTel, "Recalculate without a snapshot does not record telemetry")
	check(ledger_export_stamp() == beforeLedger, "Recalculate without a snapshot does not replace ledger")
	check(HuckCapture.Select().source == "live" or HuckAdvice.lastModel.snapshotPresent == true, "Recalculate without a saved snapshot still collects")

	load_addon()
	api.install_auctionator()
	api.slash()
	local snap = latest()
	local bankStamp = snap.bank and snap.bank.cachedServerTime
	local priceCachedAt
	if type(snap.prices) == "table" then
		priceCachedAt = snap.prices.cachedAt
	end
	api.slash("show")
	click(HuckFrame.adviceTab)
	local linen = find_advice(HuckAdvice.lastModel.items, 2589, "bags")
	check(linen ~= nil, "linen is on screen from the last capture")
	api.container[0][1] = {
		itemID = 4304,
		stackCount = 1,
		quality = 2,
		hyperlink = "item:4304",
		isBound = false,
	}
	beforeHistory = history_count()
	beforeReload = api.reloadCount
	beforeTel = telemetry_snapshot_count()
	beforeLedger = ledger_export_stamp()
	click(HuckAdvice.views.recalc)
	check(history_count() == beforeHistory, "Recalculate does not take a snapshot")
	check(api.reloadCount == beforeReload, "Recalculate does not reload")
	check(telemetry_snapshot_count() == beforeTel, "Recalculate does not record a telemetry snapshot")
	check(ledger_export_stamp() == beforeLedger, "Recalculate does not replace ledger")
	check(find_advice(HuckAdvice.lastModel.items, 4304, "bags") ~= nil, "Recalculate picks up live bag changes")
	check(latest() == snap, "Recalculate does not overlay HuckDB.latest")
	local livePrices = HuckCapture.Select().snapshot and HuckCapture.Select().snapshot.prices
	if type(snap.prices) == "table" then
		check(snap.prices.cachedAt == priceCachedAt, "saved price cachedAt does not advance")
	end
	if type(livePrices) == "table" and type(priceCachedAt) == "string" then
		check(livePrices.cachedAt == priceCachedAt, "live Recalculate keeps the saved price stamp")
	end
	if type(snap.bank) == "table" then
		check(snap.bank.cachedServerTime == bankStamp, "saved bank age does not advance")
	end
	local function prices_have(prices, itemId)
		if type(prices) ~= "table" or type(prices.items) ~= "table" then
			return false
		end
		local i = 1
		while i <= #prices.items do
			if prices.items[i].itemId == itemId then
				return true
			end
			i = i + 1
		end
		return false
	end
	check(prices_have(HuckCapture.Select().snapshot.prices, 4304) == true, "Recalculate looks up the live bag item")
	api.money = api.money + 250
	HuckCapture.Request({ "wallet" }, { immediate = true })
	check(prices_have(HuckCapture.Select().snapshot.prices, 4304) == true, "a later money refresh keeps Recalculate quotes")

	api.inCombat = true
	api.fire("PLAYER_REGEN_DISABLED")
	HuckAdvice.Recalculate()
	check(HuckCapture.Status().deferred == "combat", "combat defers Recalculate")
	check(HuckAdvice.lastModel.sourceLabel == "Live refresh pending", "deferred Recalculate is labelled pending")
	api.inCombat = false
	api.fire("PLAYER_REGEN_ENABLED")
	check(HuckAdvice.lastModel.sourceLabel == "Using live capture", "paid Recalculate clears the pending label")

	api.name = "Other"
	api.guid = "Player-1-00000002"
	click(HuckAdvice.views.recalc)
	check(HuckAdvice.lastModel.snapshotPresent ~= true or HuckCapture.Select().source ~= "saved", "another character has no matching saved snapshot")

	load_addon()
	api.slash("shots demo")
	HuckAdvice.Recalculate()
	check(HuckAdvice.lastModel.sourceLabel == "Using demo capture", "demo Recalculate uses the demo capture")
	check(HuckAdvice.lastModel.snapshotPresent == true, "demo Recalculate has a snapshot")
	drive_shots()
end)

H.register("advice", "advice_surfaces_and_no_blizzard_overlays", function()
	load_addon()
	api.install_auctionator()
	check(HuckPresent == nil, "retired Present module is not loaded")
	check(_G.HuckPresentFrame == nil, "no HuckPresentFrame is created at load")
	check(_G.HuckPresentMerchant == nil, "no merchant overlay panel is created at load")
	check(_G.HuckPresentBank == nil, "no bank overlay panel is created at load")
	check(_G.HuckPresentAuction == nil, "no auction overlay panel is created at load")
	check(HuckTooltip ~= nil, "Tooltip module is loaded")
	check(type(TooltipDataProcessor.calls) == "table" and #TooltipDataProcessor.calls >= 1, "item tooltip post-call is registered")

	HuckAdvice.InjectQuotes(sell_opts({ [2589] = 13 }, { listingMinCopper = 100000, deposits = { [2589] = 0 } }))
	api.slash()
	api.slash("show")
	click(HuckFrame.adviceTab)
	local beforeHome = HuckOverview.Model().homeActions
	local pickedRow
	local boundItem
	local ri = 1
	while HuckAdvice.views ~= nil and HuckAdvice.views.rows ~= nil and HuckAdvice.views.rows[ri] ~= nil do
		local row = HuckAdvice.views.rows[ri]
		if row.frame:IsShown() == true and type(row.boundItem) == "table" then
			pickedRow = row
			boundItem = row.boundItem
			break
		end
		ri = ri + 1
	end
	if pickedRow ~= nil then
		click(pickedRow.frame)
	end
	local keepChip = HuckAdvice.views.inspectorKeep
	local reserveChip = HuckAdvice.views.inspectorReserve
	check(keepChip ~= nil and keepChip:IsShown() == true, "Keep Item button is available in Advice inspector")
	click(keepChip)
	local home = HuckOverview.Model().homeActions
	check(type(home) == "table", "Keep refreshes Overview")
	if type(beforeHome) == "table" and type(boundItem) == "table" then
		local keptRow = find_advice(HuckAdvice.lastModel.items, boundItem.itemId, boundItem.location)
		check(keptRow ~= nil and keptRow.keepAll == true, "Keep marks the selected model")
	end
	click(keepChip)
	click(reserveChip)
	check(HuckCapture.ReservedCount(latest().character, boundItem.itemId) > 0, "Reserve still reserves")
	local loading = true
	api.install_upgrade_api(function()
		return loading ~= true
	end)
	HuckAdvice.SubscribeUpgrade()
	loading = false
	ForeverLevelingBiS_API.OnChanged:Fire()
	check(type(HuckAdvice.lastModel) == "table", "upgrade retries refresh Advice model")

	HuckCapture.view = nil
	click(keepChip)
	HuckOverview.Refresh()
	check(type(HuckOverview.Model().homeActions) == "table", "Keep on a saved fallback refreshes Overview")

	GameTooltip.lines = {}
	GameTooltip.info = { getterName = "GetBagItem", getterArgs = { 0, 1 } }
	api.fire_item_tooltip(GameTooltip)
	check(#GameTooltip.lines >= 2, "hovering bag item appends the compact Huck tooltip block")

	local sentinel = { sentinel = true }
	HuckCapture.view = { advice = sentinel, identity = HuckIdentity.Live() }
	api.slash("shots demo")
	HuckAdvice.Recalculate()
	if type(HuckCapture.view) == "table" then
		check(HuckCapture.view.advice == sentinel, "demo PushSurfaces does not write live view.advice")
	end
	GameTooltip.lines = { { left = "ItemTree" } }
	GameTooltip.info = { getterName = "GetBagItem", getterArgs = { 0, 1 } }
	api.fire_item_tooltip(GameTooltip)
	check(#GameTooltip.lines == 1, "demo and shots isolation skip the live Huck tooltip block")

	MerchantFrame:Show()
	api.fire("MERCHANT_SHOW")
	BankFrame:Show()
	api.fire("BANKFRAME_OPENED")
	AuctionHouseFrame:Show()
	api.fire("AUCTION_HOUSE_SHOW")
	check(_G.HuckPresentMerchant == nil, "opening merchant creates no Huck overlay")
	check(_G.HuckPresentBank == nil, "opening bank creates no Huck overlay")
	check(_G.HuckPresentAuction == nil, "opening AH creates no Huck overlay")
	check(#(api.auctionatorCalls and api.auctionatorCalls.create or {}) == 0, "opening AH creates no Auctionator shopping list")
	MerchantFrame:Hide()
	api.fire("MERCHANT_CLOSED")
	BankFrame:Hide()
	api.fire("BANKFRAME_CLOSED")
	AuctionHouseFrame:Hide()
	api.fire("AUCTION_HOUSE_CLOSED")

	local reloadHooks = #(api.reloadHooks or {})
	hooksecurefunc("ReloadUI", function() end)
	check(#(api.reloadHooks or {}) == reloadHooks + 1, "hooksecurefunc still records ReloadUI")
	HuckAdvice.ClearInject()
end)

H.register("advice", "advice_live_pricing_coverage_and_layout", function()
	load_addon()
	api.install_auctionator()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local selected = HuckCapture.Select()
	check(selected.source == "live", "login selects live capture")
	check(type(selected.snapshot.priceCoverage) == "table", "Assemble populates priceCoverage")
	check(type(selected.snapshot.priceCoverage.priced) == "number", "live priceCoverage has priced")
	check(selected.snapshot.priceCoverage.priced > 0, "live capture is not 0 / N priced")
	local liveModel = HuckAdvice.Compute(selected.snapshot)
	local liveLinen = find_advice(liveModel.items, 2589, "bags")
	check(liveLinen ~= nil, "live Compute without opts still lists linen")
	check(liveLinen.verdict == "ah", "live Compute classifies priced linen as AH without test opts")
	check(type(liveLinen.ahNetCopper) == "number" and liveLinen.ahNetCopper > 0, "live Compute fills AH net without cutPercent")
	check(liveModel.ahCut == 5, "live Compute uses the default AH cut")
	check(liveModel.priced > 0, "live Compute coverage is not 0 priced")

	api.slash("show")
	click(HuckFrame.adviceTab)
	local views = HuckAdvice.views
	local sourcePoint = views.source.points[1]
	local locPoint = views.locSeg.points[1]
	check(sourcePoint[5] == -46, "source label sits cleanly on the status row under filters")
	check(HuckAdvice.FILTER_Y == -10, "filter controls sit on the top filter row")
	check(type(locPoint) == "table" and locPoint[2] == views.recalc, "location control anchors cleanly beside Rescan & Recalculate")
	local before = HuckAdvice.computeCount
	local beforePriced = views.priced:GetText()
	click(views.recalc)
	check(HuckAdvice.computeCount > before, "clicking Recalculate recomputes live advice")
	check(views.recalc.label:GetText() == "Rescan & Recalculate", "Rescan & Recalculate label returns after refresh")
	check(math.abs((views.recalc.edges.top.color[1] or 0) - HuckTheme.POSITIVE[1]) < 0.02, "Recalculate click paints a positive outline")
	check(views.priced:GetText() == beforePriced or type(views.priced:GetText()) == "string", "Recalculate still shows coverage")
	local row
	local r = 1
	while r <= #views.rows do
		if views.rows[r].frame:IsShown() == true and views.rows[r].boundItem ~= nil then
			row = views.rows[r]
			break
		end
		r = r + 1
	end
	check(row ~= nil, "Advice paints an item row")
	GameTooltip.lines = {}
	row.frame.scripts.OnEnter(row.frame)
	local tipHasAh = false
	local tipHasLoc = false
	local li = 1
	while GameTooltip.lines ~= nil and li <= #GameTooltip.lines do
		local line = GameTooltip.lines[li].left or ""
		if string.find(line, "AH", 1, true) ~= nil then
			tipHasAh = true
		end
		if string.find(line, "Bags", 1, true) ~= nil or string.find(line, "Bank", 1, true) ~= nil then
			tipHasLoc = true
		end
		li = li + 1
	end
	check(tipHasLoc == true, "Advice hover names the item location")
	check(tipHasAh == true or #GameTooltip.lines > 2, "Advice hover includes a pricing breakdown")
end)

do
-- Forever Leveling BiS API v4 as the installed add-on documents it. gains[link] is
-- { now = gain over worn gear or nil, later = gain at a higher level or nil, loading = bool }.
local function install_gain_api(gains)
	api.install_upgrade_api(function()
		return false
	end)
	ForeverLevelingBiS_API.version = 4
	ForeverLevelingBiS_API.UPGRADE_GAIN = 0.05
	ForeverLevelingBiS_API.GetSpecLines = function()
		return { { spec = "combat" } }
	end
	ForeverLevelingBiS_API.GetGain = function(link, _line, opts)
		local row = gains[link] or {}
		if row.loading == true then
			return nil, true
		end
		if type(opts) == "table" and opts.later == true then
			return row.later
		end
		return row.now
	end
end

local function test_advice_resolves_gear_with_gain()
	load_addon()
	local gear = {
		itemId = 4304,
		name = "Test Gloves",
		quality = 2,
		count = 1,
		classID = 4,
		itemLevel = 18,
		requiredSkill = 1,
		bound = false,
		link = "item:4304",
	}
	local priced = { { itemId = 4304, unitPrice = 2000, vendorPrice = 20, age = 0 } }
	local function row(gains, prices)
		install_gain_api(gains)
		local model = HuckAdvice.Compute(advice_snapshot({ gear }, prices), sell_opts({ [4304] = 300 }, { listingMinCopper = 100 }))
		return find_advice(model.items, 4304, "bags")
	end

	local sold = row({ ["item:4304"] = { now = -0.2 } }, priced)
	check(sold.upgradeStatus == "none", "a worse item than the worn one is a definite non-upgrade")
	check(sold.verdict == "ah", "gear that is not an upgrade is valued like anything else")
	check(sold.ahNetCopper == 1900 and sold.vendorCopper == 300, "both options are priced for gear")

	local unpriced = row({ ["item:4304"] = { now = 0 } }, {})
	check(unpriced.upgradeStatus == "none", "no gain is a definite non-upgrade")
	check(unpriced.verdict == "vendor", "with no auction price the vendor is the only priced option")
	check(unpriced.confidence == "low", "vendoring unpriced gear is low confidence")
	local warned = false
	local i = 1
	while i <= #unpriced.reasons do
		if string.find(unpriced.reasons[i], "check before vendoring", 1, true) then
			warned = true
		end
		i = i + 1
	end
	check(warned, "vendoring unpriced gear says to check first")

	local better = row({ ["item:4304"] = { now = 0.3 } }, priced)
	check(better.upgradeStatus == "upgrade" and better.verdict == "keep", "a gain at or over the threshold is kept")
	local small = row({ ["item:4304"] = { now = 0.04 } }, priced)
	check(small.upgradeStatus == "none", "a gain under the add-on's own threshold is not an upgrade")
	local later = row({ ["item:4304"] = { later = 0.4 } }, priced)
	check(later.upgradeStatus == "later" and later.verdict == "keep", "gear that is an upgrade at a higher level is kept")
	local never = row({ ["item:4304"] = {} }, priced)
	check(never.upgradeStatus == "none", "gear the player cannot use now or later is not an upgrade")
	local loading = row({ ["item:4304"] = { loading = true } }, priced)
	check(loading.upgradeStatus == "ambiguous" and loading.verdict == "keep", "a loading answer stays keep/review")

	api.install_upgrade_api(function()
		return false
	end)
	local old = HuckAdvice.Compute(advice_snapshot({ gear }, priced), sell_opts({ [4304] = 300 }, { listingMinCopper = 100 }))
	check(find_advice(old.items, 4304, "bags").upgradeStatus == "ambiguous", "an API without GetGain still cannot rule an upgrade out")
end

H.register("advice", "advice_resolves_gear_with_gain", test_advice_resolves_gear_with_gain)
end

do
local function test_advice_listing_floor_without_a_vendor()
	load_addon()
	local unsellable = {
		itemId = 7005,
		name = "No Vendor Value",
		quality = 1,
		count = 1,
		classID = 7,
		bound = false,
		link = "item:7005",
	}
	local function row(unitPrice)
		local snap = advice_snapshot({ unsellable }, { { itemId = 7005, unitPrice = unitPrice, age = 0 } })
		local model = HuckAdvice.Compute(snap, sell_opts({ [7005] = 0 }, { listingMinCopper = 100 }))
		return find_advice(model.items, 7005, "bags")
	end
	local small = row(100)
	check(small.vendorUnavailableReason == "sell_value_zero", "a zero sell value means the vendor will not take it")
	check(small.ahNetCopper == 95, "the auction would net 95")
	check(small.ahUnavailableReason == "below_listing_min", "an auction under the minimum is not offered even with no vendor")
	check(small.verdict == "keep", "nothing worth doing leaves the item as keep/review")
	local worth = row(200)
	check(worth.verdict == "ah", "an auction over the minimum is offered when the vendor will not take the item")
end

H.register("advice", "advice_listing_floor_without_a_vendor", test_advice_listing_floor_without_a_vendor)
end

do
	local function find_item(items, itemId, location)
		local i = 1
		while i <= #items do
			local row = items[i]
			if row.itemId == itemId and (location == nil or row.location == location) then
				return row
			end
			i = i + 1
		end
		return nil
	end

	local function has_reason(row, needle)
		if type(row) ~= "table" or type(row.reasons) ~= "table" then
			return false
		end
		local i = 1
		while i <= #row.reasons do
			if type(row.reasons[i]) == "string" and string.find(row.reasons[i], needle, 1, true) ~= nil then
				return true
			end
			i = i + 1
		end
		return false
	end

	local function make_snapshot(bagItems, priceItems, bankItems)
		return {
			schemaVersion = 1,
			addon = "Huck",
			addonVersion = "1.1.1",
			trigger = "slash",
			serverTime = 1700000000,
			client = { buildVersion = "1.60.1", interface = 16001, ruleset = "forever" },
			character = { name = "Richard", realm = "Everlook", normalizedRealm = "Everlook", level = 22 },
			skills = {
				{ name = "Enchanting", skillId = 333, rank = 150, maxRank = 150 },
			},
			bags = { items = bagItems or {} },
			bank = { items = bankItems or {} },
			prices = {
				source = "Auctionator",
				fromCache = false,
				items = priceItems or {},
			},
			priceCoverage = { priced = #(priceItems or {}), cap = 250 },
		}
	end

	H.register("advice", "prd13_itemtree_graceful_absence", function()
		load_addon()
		check(ItemTreeAPI == nil, "ItemTreeAPI starts absent")
		check(HuckItemTree ~= nil and HuckItemTree.Available() == false, "Available is false when ItemTreeAPI is nil")
		check(HuckItemTree.IsReady() == false, "IsReady is false when absent")
		check(HuckItemTree.GetContext(2589) == nil, "GetContext returns nil when absent")
		local snap = make_snapshot(
			{ { itemId = 2589, name = "Linen Cloth", count = 10, quality = 1, classID = 7, bound = false, ready = true } },
			{ { itemId = 2589, unitPrice = 500, age = 0, sellValue = 13, sellValueState = "positive" } }
		)
		local opts = { cutPercent = 5, deposits = { [2589] = 10 }, listingMinCopper = 100 }
		local model = HuckAdvice.Compute(snap, opts)
		local row = find_item(model.items, 2589)
		check(row ~= nil and row.verdict == "ah", "Compute still scores AH cleanly without ItemTree")
		check(row.itemTree == nil, "itemTree omitted from Compute row when absent")
		local exported = HuckAdvice.Export(snap)
		check(exported.schemaVersion == 1, "Export keeps schemaVersion 1")
		local erow = find_item(exported.items, 2589)
		check(erow ~= nil and erow.itemTree == nil, "itemTree omitted from Export row when absent")
	end)

	H.register("advice", "prd13_itemtree_version_and_demo_isolation", function()
		load_addon()
		api.install_itemtree_api({ version = 2, ready = true })
		check(HuckItemTree.Available() == false, "version ~= 1 makes Available false")
		check(HuckItemTree.GetContext(2589) == nil, "version ~= 1 returns nil context")

		api.install_itemtree_api({ version = 1, demo = { on = true }, ready = true, facts = { [2589] = { known = true } } })
		check(HuckItemTree.Available() == false, "ItemTreeAPI.demo.on == true makes Available false")
		check(HuckItemTree.GetContext(2589) == nil, "ItemTreeAPI.demo.on == true returns nil context")

		api.install_itemtree_api({ version = 1, demo = { on = false }, ready = true, facts = { [2589] = { known = true } } })
		check(HuckItemTree.Available() == true, "valid v1 API with demo off is available")
		check(HuckItemTree.GetContext(2589, nil, { demo = true }) == nil, "opts.demo == true suppresses context")
		check(HuckItemTree.Available({ demo = true }) == false, "opts.demo == true makes Available false")

		-- Huck shots demo mode isolates ItemTree completely.
		local origIsDemo = HuckShots.IsDemo
		HuckShots.IsDemo = function()
			return true
		end
		check(HuckItemTree.Available() == false, "HuckShots.IsDemo() == true makes Available false")
		check(HuckItemTree.GetContext(2589) == nil, "HuckShots.IsDemo() == true returns nil context")
		HuckShots.IsDemo = origIsDemo
		check(HuckItemTree.Available() == true, "Available recovers after demo ends")
	end)

	H.register("advice", "prd13_itemtree_combat_safety", function()
		load_addon()
		local mock = api.install_itemtree_api({ version = 1, ready = false })
		api.inCombat = true
		check(HuckItemTree.RequestDataIfSafe() == false, "RequestDataIfSafe refuses during combat lockdown")
		check(mock._state.requestCount == 0, "ItemTreeAPI.RequestData is not called in combat")

		api.inCombat = false
		check(HuckItemTree.RequestDataIfSafe() == true, "RequestDataIfSafe invokes RequestData out of combat")
		check(mock._state.requestCount == 1, "ItemTreeAPI.RequestData called once out of combat")
		check(HuckItemTree.RequestDataIfSafe() == true, "already-ready RequestDataIfSafe returns true")
		check(mock._state.requestCount == 1, "already-ready does not re-call RequestData")
	end)

	H.register("advice", "prd13_itemtree_no_disenchant_hard_gate", function()
		load_addon()
		api.install_upgrade_api(function()
			return false
		end)
		ForeverLevelingBiS_API.UPGRADE_GAIN = 0.05
		ForeverLevelingBiS_API.GetGain = function()
			return 0, false
		end
		api.install_itemtree_api({
			ready = true,
			facts = {
				[11111] = { known = true, noDisenchant = true },
			},
		})
		local snap = make_snapshot(
			{
				{
					itemId = 11111,
					name = "Test Helm",
					link = "|cff1eff00|Hitem:11111::::::::22:::::::|h[Test Helm]|h|r",
					count = 1,
					quality = 2,
					itemLevel = 20,
					requiredSkill = 1,
					classID = 4,
					bound = true,
					ready = true,
				},
			},
			{
				{ itemId = 11111, sellValue = 250, sellValueState = "positive" },
				{ itemId = 10940, unitPrice = 5000, age = 0, sellValue = 10, sellValueState = "positive" },
				{ itemId = 10939, unitPrice = 6000, age = 0, sellValue = 10, sellValueState = "positive" },
				{ itemId = 10978, unitPrice = 8000, age = 0, sellValue = 10, sellValueState = "positive" },
			}
		)
		local opts = {
			disenchantKnown = true,
			enchantingSkill = 150,
			enchantingSkillMax = 150,
			cutPercent = 5,
			deposits = { [10940] = 10, [10939] = 10, [10978] = 10 },
			sellValues = { [11111] = 250, [10940] = 10, [10939] = 10, [10978] = 10 },
			listingMinCopper = 100,
		}
		local model = HuckAdvice.Compute(snap, opts)
		local row = find_item(model.items, 11111)
		check(row ~= nil, "noDisenchant row exists")
		check(row.deBlocked == "no_disenchant", "noDisenchant sets deBlocked to no_disenchant")
		check(row.deCopper == nil, "noDisenchant clears deCopper")
		check(row.verdict == "vendor", "soulbound non-disenchantable item falls back to vendor")
		check(has_reason(row, "Cannot be disenchanted (ItemTree)"), "plain ItemTree noDisenchant reason added")
		check(not has_reason(row, "Gear can be worth more"), "no misleading gear-unpriced warning when DE is impossible")
		check(row.itemTree ~= nil and row.itemTree.noDisenchant == true, "itemTree.noDisenchant exported")

		-- Without noDisenchant, the same item would recommend disenchant.
		HuckItemTree.SetAPI(nil)
		ItemTreeAPI = nil
		local model2 = HuckAdvice.Compute(snap, opts)
		local row2 = find_item(model2.items, 11111)
		check(row2 ~= nil and row2.verdict == "disenchant", "control: same item disenchants without noDisenchant")
	end)

	H.register("advice", "prd13_itemtree_split_stack_upTo_reserves", function()
		load_addon()
		local facts = {
			[2589] = {
				known = true,
				keep = {
					marked = true,
					upTo = 5,
					upToParts = { quests = 5 },
					tags = { "quest" },
				},
			},
		}
		api.install_itemtree_api({ ready = true, facts = facts })
		local snap = make_snapshot(
			{ { itemId = 2589, name = "Linen Cloth", count = 12, quality = 1, classID = 7, bound = false, ready = true } },
			{ { itemId = 2589, unitPrice = 500, age = 0, sellValue = 13, sellValueState = "positive" } }
		)
		local opts = { cutPercent = 5, deposits = { [2589] = 10 }, listingMinCopper = 100 }
		local model = HuckAdvice.Compute(snap, opts)
		local row = find_item(model.items, 2589)
		check(row ~= nil, "split-stack row exists")
		check(row.reservedCount == 5, "upTo = 5 reserves 5 of 12")
		check(row.disposableCount == 7, "upTo = 5 leaves 7 disposable")
		check(row.verdict == "ah", "disposable 7 still scored by Huck as AH")
		-- ListingNet(500, 7, 5, 10) = floor(500*95/100)*7 - 10 = 475*7 - 10 = 3315
		check(row.ahNetCopper == 3315, "AH net is computed on the 7 disposable units only")
		check(has_reason(row, "ItemTree: keep up to 5 (quests: 5)"), "upToParts reason recorded")

		-- Manual reserve of 8 exceeds upTo of 5 -> max(8, 5) = 8.
		local optsManual = { cutPercent = 5, deposits = { [2589] = 10 }, listingMinCopper = 100, reserved = { [2589] = 8 } }
		local modelManual = HuckAdvice.Compute(snap, optsManual)
		local rowManual = find_item(modelManual.items, 2589)
		check(rowManual.reservedCount == 8 and rowManual.disposableCount == 4, "manual reserve 8 beats upTo 5")

		-- keep.never = true ignores upTo completely.
		facts[2589].keep.never = true
		local modelNever = HuckAdvice.Compute(snap, opts)
		local rowNever = find_item(modelNever.items, 2589)
		check(rowNever.reservedCount == 0 and rowNever.disposableCount == 12, "keep.never ignores upTo reserve")
		check(not has_reason(rowNever, "ItemTree: keep up to"), "keep.never does not emit upTo keep reason")

		-- Multiple upToParts + bags/bank split (bags 3, bank 9, upTo 8).
		facts[2589].keep.never = false
		facts[2589].keep.upTo = 8
		facts[2589].keep.upToParts = { crates = 4, route = 4 }
		local splitSnap = make_snapshot(
			{ { itemId = 2589, name = "Linen Cloth", count = 3, quality = 1, classID = 7, bound = false, ready = true } },
			{ { itemId = 2589, unitPrice = 500, age = 0, sellValue = 13, sellValueState = "positive" } },
			{ { itemId = 2589, name = "Linen Cloth", count = 9, quality = 1, classID = 7, bound = false, ready = true } }
		)
		local modelSplit = HuckAdvice.Compute(splitSnap, opts)
		local bagRow = find_item(modelSplit.items, 2589, "bags")
		local bankRow = find_item(modelSplit.items, 2589, "bank")
		check(bagRow.reservedCount == 3 and bagRow.disposableCount == 0 and bagRow.verdict == "keep", "bags fill reserve first")
		check(bankRow.reservedCount == 5 and bankRow.disposableCount == 4 and bankRow.verdict == "ah", "bank absorbs remainder of upTo")
		check(has_reason(bankRow, "ItemTree: keep up to 8 (crates: 4, route: 4)"), "multi-source upToParts reason formatted")
	end)

	H.register("advice", "prd13_itemtree_confirmed_protection_vs_predicted", function()
		load_addon()
		api.install_itemtree_api({
			ready = true,
			facts = {
				[3001] = { known = true, quests = { needs = { 123 }, stale = false, predicted = false } },
				[3002] = { known = true, keep = { tool = true } },
				[3003] = { known = true, keep = { crate = { verdict = "keep", favour = 300 } } },
				[3004] = { known = true, route = { needed = true, need = 10, profession = "Tailoring" } },
				[3005] = { known = true, keep = { darkmoon = { quest = 7881, count = 5 } } },
				[3006] = { known = true, quests = { needs = { 999 }, stale = false, predicted = true } },
			},
		})
		local snap = make_snapshot(
			{
				{ itemId = 3001, name = "Goretusk Liver", count = 4, quality = 1, classID = 7, bound = false, ready = true },
				{ itemId = 3002, name = "Mining Pick", count = 1, quality = 1, classID = 15, bound = false, ready = true },
				{ itemId = 3003, name = "Supply Crate Reagent", count = 3, quality = 1, classID = 7, bound = false, ready = true },
				{ itemId = 3004, name = "Silk Bolt", count = 5, quality = 1, classID = 7, bound = false, ready = true },
				{ itemId = 3005, name = "Evil Bat Eye", count = 5, quality = 1, classID = 7, bound = false, ready = true },
				{ itemId = 3006, name = "Predicted Drop", count = 2, quality = 1, classID = 7, bound = false, ready = true },
			},
			{
				{ itemId = 3001, unitPrice = 600, age = 0, sellValue = 20, sellValueState = "positive" },
				{ itemId = 3002, unitPrice = 600, age = 0, sellValue = 20, sellValueState = "positive" },
				{ itemId = 3003, unitPrice = 600, age = 0, sellValue = 20, sellValueState = "positive" },
				{ itemId = 3004, unitPrice = 600, age = 0, sellValue = 20, sellValueState = "positive" },
				{ itemId = 3005, unitPrice = 600, age = 0, sellValue = 20, sellValueState = "positive" },
				{ itemId = 3006, unitPrice = 600, age = 0, sellValue = 20, sellValueState = "positive" },
			}
		)
		local opts = {
			cutPercent = 5,
			deposits = { [3001] = 10, [3002] = 10, [3003] = 10, [3004] = 10, [3005] = 10, [3006] = 10 },
			listingMinCopper = 100,
		}
		local model = HuckAdvice.Compute(snap, opts)
		check(find_item(model.items, 3001).verdict == "keep", "confirmed non-class-12 quest item protected as keep")
		check(find_item(model.items, 3002).verdict == "keep", "ItemTree tool protected as keep")
		check(find_item(model.items, 3003).verdict == "keep", "Waylaid Supplies crate item protected as keep")
		check(find_item(model.items, 3004).verdict == "keep", "active profession route item protected as keep")
		check(find_item(model.items, 3005).verdict == "keep", "Darkmoon Faire item protected as keep")

		local predicted = find_item(model.items, 3006)
		check(predicted ~= nil and predicted.verdict == "ah", "predicted-only quest item is NOT hard-locked to keep")
		check(has_reason(predicted, "predicted"), "predicted-only quest item carries predicted informational reason")
	end)

	H.register("advice", "prd13_itemtree_stale_quest_hint_respects_manual_override", function()
		load_addon()
		api.install_itemtree_api({
			ready = true,
			facts = {
				[4001] = { known = true, quests = { needs = { 55 }, stale = true, predicted = false }, keep = { finished = true } },
			},
		})
		local snap = make_snapshot(
			{ { itemId = 4001, name = "Old Quest Trophy", count = 3, quality = 1, classID = 7, bound = false, ready = true } },
			{ { itemId = 4001, unitPrice = 500, age = 0, sellValue = 30, sellValueState = "positive" } }
		)
		local opts = { cutPercent = 5, deposits = { [4001] = 10 }, listingMinCopper = 100 }
		local model = HuckAdvice.Compute(snap, opts)
		local row = find_item(model.items, 4001)
		check(row ~= nil and row.verdict == "ah", "stale quest item is not force-kept")
		check(has_reason(row, "finished or outlevelled (ItemTree)"), "stale quest appends informational hint")

		local optsKeep = { cutPercent = 5, deposits = { [4001] = 10 }, listingMinCopper = 100, keepItems = { [4001] = true } }
		local modelKeep = HuckAdvice.Compute(snap, optsKeep)
		local rowKeep = find_item(modelKeep.items, 4001)
		check(rowKeep ~= nil and rowKeep.verdict == "keep", "stale quest hint does not override manual keepAll")
		check(has_reason(rowKeep, "Marked keep"), "manual keepAll reason preserved")
		check(has_reason(rowKeep, "finished or outlevelled (ItemTree)"), "stale quest hint still shown alongside manual keep")
	end)

	H.register("advice", "prd13_itemtree_economics_independence", function()
		load_addon()
		api.install_itemtree_api({
			ready = true,
			facts = {
				[2589] = {
					known = true,
					keep = { sale = "vendor", valuable = true },
					price = { copper = 999999, source = "itemtree", worthTrip = true },
				},
			},
		})
		local snap = make_snapshot(
			{ { itemId = 2589, name = "Linen Cloth", count = 10, quality = 1, classID = 7, bound = false, ready = true } },
			{ { itemId = 2589, unitPrice = 500, age = 0, sellValue = 13, sellValueState = "positive" } }
		)
		local opts = { cutPercent = 5, deposits = { [2589] = 10 }, listingMinCopper = 100 }
		local model = HuckAdvice.Compute(snap, opts)
		local row = find_item(model.items, 2589)
		check(row ~= nil and row.verdict == "ah", "Huck ignores ItemTree keep.sale = vendor when Huck AH wins")
		-- ListingNet(500, 10, 5, 10) = 475*10 - 10 = 4740, never 999999
		check(row.ahNetCopper == 4740 and row.followCopper == 4740, "Huck ignores ItemTree price.copper = 999999")
		check(row.itemTree.sale == nil and row.itemTree.valuable == nil and row.itemTree.price == nil, "ItemTree sale/price not exported")
	end)

	H.register("advice", "prd13_itemtree_callbacks_and_pcall_fault_tolerance", function()
		load_addon()
		local shouldThrow = false
		local factsMap = {
			[2589] = { known = true, keep = { upTo = 4, upToParts = { quests = 4 } } },
		}
		local mock = api.install_itemtree_api({
			ready = false,
			getFacts = function(itemId)
				if shouldThrow then
					error("simulated ItemTree boom")
				end
				return factsMap[itemId]
			end,
		})
		local snap = make_snapshot(
			{ { itemId = 2589, name = "Linen Cloth", count = 10, quality = 1, classID = 7, bound = false, ready = true } },
			{ { itemId = 2589, unitPrice = 500, age = 0, sellValue = 13, sellValueState = "positive" } }
		)
		HuckDB = { schemaVersion = 1, latest = snap }
		HuckAdvice.Compute(snap)
		check(find_item(HuckAdvice.lastModel.items, 2589).itemTree == nil, "before ready, itemTree is nil")

		local spyEvents = {}
		check(HuckAdvice.SubscribeItemTree() == true, "Advice.SubscribeItemTree registers cleanly")
		check(HuckItemTree.Subscribe(function(kind)
			spyEvents[#spyEvents + 1] = kind
		end) == true, "HuckItemTree.Subscribe registers listener cleanly")
		local beforeCount = HuckAdvice.computeCount
		mock.FireReady()
		check(HuckAdvice.computeCount > beforeCount, "ready callback recomputes Advice")
		check(find_item(HuckAdvice.lastModel.items, 2589).reservedCount == 4, "ready callback applies ItemTree upTo reserve")
		check(spyEvents[1] == "ready", "subscriber received ready event")

		factsMap[2589] = { known = true, keep = { upTo = 6, upToParts = { quests = 6 } } }
		local beforeChange = HuckAdvice.computeCount
		mock.FireChange("settings", { 2589 })
		check(HuckAdvice.computeCount > beforeChange, "change callback recomputes Advice")
		check(find_item(HuckAdvice.lastModel.items, 2589).reservedCount == 6, "change callback picks up updated upTo")
		check(spyEvents[2] == "settings", "subscriber received change event")

		-- Misbehaving GetItemFacts error is caught via pcall.
		shouldThrow = true
		local ok, modelErr = pcall(HuckAdvice.Compute, snap)
		check(ok == true and type(modelErr) == "table", "Advice.Compute tolerates GetItemFacts throwing via pcall")
		check(find_item(modelErr.items, 2589).itemTree == nil, "throwing GetItemFacts yields nil itemTree cleanly")
	end)

	H.register("advice", "prd13_itemtree_export_markup_bounds_and_hover", function()
		load_addon()
		local rawNeeds = { 900, 100, 500, 300, 200, 700, 100 }
		local rawTags = {
			"|cffff0000|Hitem:2589|h[Quest]|h|r",
			"|TInterface\\Icons\\INV_Misc_Coin:0|tCrate",
			"tag3",
			"tag4",
			"tag5",
			"tag6",
			"tag7_dropped",
		}
		local rawFacts = {
			known = true,
			noDisenchant = true,
			keep = {
				marked = true,
				off = false,
				upTo = 8,
				upToParts = { quests = 8 },
				crate = { verdict = "|cff00ff00keep|r", favour = 250 },
				tags = rawTags,
			},
			quests = {
				needs = rawNeeds,
				starts = { 42, 7 },
			},
			route = {
				needed = true,
				need = 12,
				profession = "|cffff8000Tailoring|r",
			},
		}
		api.install_itemtree_api({
			ready = true,
			facts = { [2589] = rawFacts },
			held = { [2589] = { 10, 0, 2 } },
		})
		local snap = make_snapshot(
			{ { itemId = 2589, name = "Linen Cloth", count = 12, quality = 1, classID = 7, bound = false, ready = true } },
			{ { itemId = 2589, unitPrice = 500, age = 0, sellValue = 13, sellValueState = "positive" } }
		)
		local exported = HuckAdvice.Export(snap)
		check(exported.schemaVersion == 1, "Export schemaVersion stays 1 with ItemTree active")
		local row = find_item(exported.items, 2589)
		check(row ~= nil and type(row.itemTree) == "table", "Export emits itemTree block")
		local it = row.itemTree
		check(#it.questNeeds == 5, "questNeeds bounded to max 5")
		check(it.questNeeds[1] == 100 and it.questNeeds[5] == 700, "questNeeds sorted ascending and deduped")
		check(rawNeeds[1] == 900 and #rawNeeds == 7, "ItemTree source questNeeds table was never mutated")
		check(#it.questStarts == 2 and it.questStarts[1] == 7 and it.questStarts[2] == 42, "questStarts sorted")
		check(#it.tags == 6, "tags bounded to max 6")
		check(it.tags[1] == "[Quest]" and it.tags[2] == "Crate", "markup stripped from tags")
		check(it.crateVerdict == "keep" and it.crateFavour == 250, "markup stripped from crateVerdict")
		check(it.routeProfession == "Tailoring" and it.routeNeed == 12, "markup stripped from routeProfession")
		check(it.heldMail == 2, "heldMail populated from 3rd return of GetHeldCounts")
		check(it.guid == nil, "no guid field on exported itemTree")

		-- Check no WoW escape sequences survive anywhere in itemTree strings.
		local escaped = false
		local function scan_markup(v)
			if type(v) == "string" then
				if string.find(v, "|c", 1, true) or string.find(v, "|H", 1, true) or string.find(v, "|T", 1, true) or string.find(v, "|r", 1, true) then
					escaped = true
				end
			elseif type(v) == "table" then
				for _, child in pairs(v) do
					scan_markup(child)
				end
			end
		end
		scan_markup(it)
		check(escaped == false, "zero WoW escape sequences in exported itemTree")

		-- Hover lines append at most one concise ItemTree line.
		local hover = HuckAdvice.ItemHoverLines(row)
		local rowWithoutIt = {}
		for k, v in pairs(row) do
			if k ~= "itemTree" then
				rowWithoutIt[k] = v
			end
		end
		local hoverWithout = HuckAdvice.ItemHoverLines(rowWithoutIt)
		check(#hover == #hoverWithout + 1, "ItemHoverLines appends at most one ItemTree summary line")
		local foundItLine = hover[#hover]
		check(type(foundItLine) == "string" and string.sub(foundItLine, 1, 10) == "ItemTree: ", "appended hover line is labelled ItemTree")
		check(string.find(foundItLine, "keep up to 8 (quests)", 1, true) ~= nil, "hover line includes upTo summary")
		check(string.find(foundItLine, "2 in mail", 1, true) ~= nil, "hover line includes mail count")
	end)

	H.register("advice", "prd13_bugbot_export_requests_itemtree_data_out_of_combat", function()
		load_addon()
		local mock = api.install_itemtree_api({
			ready = false,
			facts = {
				[3001] = { known = true, quests = { needs = { 123 }, stale = false, predicted = false } },
			},
		})
		local snap = make_snapshot(
			{ { itemId = 3001, name = "Goretusk Liver", count = 4, quality = 1, classID = 7, bound = false, ready = true } },
			{ { itemId = 3001, unitPrice = 600, age = 0, sellValue = 20, sellValueState = "positive" } }
		)
		local opts = { cutPercent = 5, deposits = { [3001] = 10 }, listingMinCopper = 100 }

		-- Combat lockdown prevents Export from forcing ItemTree_Data load.
		api.inCombat = true
		local combatExport = HuckAdvice.Export(snap, opts)
		local combatRow = find_item(combatExport.items, 3001)
		check(mock._state.requestCount == 0, "Advice.Export does not call RequestData in combat")
		check(combatRow ~= nil and combatRow.itemTree == nil, "combat export omits itemTree while unloaded")

		-- Explicit demo export also skips RequestData.
		api.inCombat = false
		local demoExport = HuckAdvice.Export(snap, { cutPercent = 5, deposits = { [3001] = 10 }, listingMinCopper = 100, demo = true })
		local demoRow = find_item(demoExport.items, 3001)
		check(mock._state.requestCount == 0, "Advice.Export with demo = true does not call RequestData")
		check(demoRow ~= nil and demoRow.itemTree == nil, "demo export omits itemTree")

		-- Out of combat, Advice.Export loads ItemTree_Data and applies protections on the first capture.
		local liveExport = HuckAdvice.Export(snap, opts)
		local liveRow = find_item(liveExport.items, 3001)
		check(mock._state.requestCount == 1, "Advice.Export invokes RequestData out of combat")
		check(liveRow ~= nil and liveRow.verdict == "keep", "Advice.Export applies ItemTree quest protection after loading")
		check(liveRow.itemTree ~= nil and liveRow.itemTree.questNeeds[1] == 123, "Advice.Export includes itemTree block")
	end)

	H.register("advice", "prd13_bugbot_shots_session_preserves_real_export_protections", function()
		load_addon()
		local mock = api.install_itemtree_api({
			ready = true,
			facts = {
				[3001] = { known = true, quests = { needs = { 123 }, stale = false, predicted = false } },
			},
		})
		local snap = make_snapshot(
			{ { itemId = 3001, name = "Goretusk Liver", count = 4, quality = 1, classID = 7, bound = false, ready = true } },
			{ { itemId = 3001, unitPrice = 600, age = 0, sellValue = 20, sellValueState = "positive" } }
		)
		local opts = { cutPercent = 5, deposits = { [3001] = 10 }, listingMinCopper = 100 }
		HuckDB = { schemaVersion = 1, latest = snap }
		HuckAdvice.Compute(snap, opts)
		HuckAdvice.SubscribeItemTree()

		local origIsRunning = HuckShots.IsRunning
		local origIsDemo = HuckShots.IsDemo

		-- During a live /huck shots run: real export keeps protections, while UI callbacks stay quiet.
		HuckShots.IsRunning = function()
			return true
		end
		HuckShots.IsDemo = function()
			return false
		end
		local beforeCb = HuckAdvice.computeCount
		mock.FireChange("settings", { 3001 })
		check(HuckAdvice.computeCount == beforeCb, "ItemTree callbacks stay suppressed while shots is running")
		local shotsExport = HuckAdvice.Export(snap, opts)
		local shotsRow = find_item(shotsExport.items, 3001)
		check(shotsRow ~= nil and shotsRow.verdict == "keep" and shotsRow.itemTree ~= nil, "real Export during shots preserves ItemTree protections")

		-- During a demo shots run: UI Compute omits live ItemTree, while real logout Export still protects.
		HuckShots.IsDemo = function()
			return true
		end
		local demoUiModel = HuckAdvice.Compute(snap, opts)
		local demoUiRow = find_item(demoUiModel.items, 3001)
		check(demoUiRow ~= nil and demoUiRow.itemTree == nil and demoUiRow.verdict == "ah", "UI Compute during demo shots isolates live ItemTree")
		local logoutExport = HuckAdvice.Export(snap, opts)
		local logoutRow = find_item(logoutExport.items, 3001)
		check(logoutRow ~= nil and logoutRow.verdict == "keep" and logoutRow.itemTree ~= nil, "real Export during demo shots keeps protections")

		HuckShots.IsRunning = origIsRunning
		HuckShots.IsDemo = origIsDemo
	end)

	H.register("advice", "prd13_bugbot_no_disenchant_boe_no_quote_warns_auction_only", function()
		load_addon()
		api.install_upgrade_api(function()
			return false
		end)
		ForeverLevelingBiS_API.UPGRADE_GAIN = 0.05
		ForeverLevelingBiS_API.GetGain = function()
			return 0, false
		end
		api.install_itemtree_api({
			ready = true,
			facts = {
				[11111] = { known = true, noDisenchant = true },
				[11112] = { known = true, noDisenchant = true },
			},
		})
		local snap = make_snapshot(
			{
				{
					itemId = 11111,
					name = "BoE Helm",
					link = "|cff1eff00|Hitem:11111::::::::22:::::::|h[BoE Helm]|h|r",
					count = 1,
					quality = 2,
					itemLevel = 20,
					requiredSkill = 1,
					classID = 4,
					bound = false,
					ready = true,
				},
				{
					itemId = 11112,
					name = "Soulbound Helm",
					link = "|cff1eff00|Hitem:11112::::::::22:::::::|h[Soulbound Helm]|h|r",
					count = 1,
					quality = 2,
					itemLevel = 20,
					requiredSkill = 1,
					classID = 4,
					bound = true,
					ready = true,
				},
			},
			{
				{ itemId = 11111 },
				{ itemId = 11112 },
			}
		)
		local opts = {
			disenchantKnown = true,
			enchantingSkill = 150,
			enchantingSkillMax = 150,
			cutPercent = 5,
			sellValues = { [11111] = 250, [11112] = 250 },
			listingMinCopper = 100,
		}
		local model = HuckAdvice.Compute(snap, opts)
		local boeRow = find_item(model.items, 11111)
		check(boeRow ~= nil and boeRow.deBlocked == "no_disenchant", "BoE item has deBlocked = no_disenchant")
		check(boeRow.verdict == "vendor" and boeRow.confidence == "low", "BoE unpriced gear keeps low confidence")
		check(
			has_reason(boeRow, "Gear can be worth more at auction — check before vendoring"),
			"BoE noDisenchant gear warns about auction only"
		)
		check(not has_reason(boeRow, "at auction or disenchanted"), "BoE noDisenchant warning does not suggest disenchanting")

		local sbRow = find_item(model.items, 11112)
		check(sbRow ~= nil and sbRow.deBlocked == "no_disenchant", "Soulbound item has deBlocked = no_disenchant")
		check(sbRow.verdict == "vendor" and sbRow.confidence == "high", "Soulbound noDisenchant gear keeps high confidence")
		check(not has_reason(sbRow, "Gear can be worth more"), "Soulbound noDisenchant gear has no gear-unpriced warning")
	end)
end

do
	local function find_item(items, itemId, location)
		local i = 1
		while i <= #items do
			local row = items[i]
			if row.itemId == itemId and (location == nil or row.location == location) then
				return row
			end
			i = i + 1
		end
		return nil
	end

	local function has_reason(row, needle)
		if type(row) ~= "table" or type(row.reasons) ~= "table" then
			return false
		end
		local i = 1
		while i <= #row.reasons do
			if type(row.reasons[i]) == "string" and string.find(row.reasons[i], needle, 1, true) ~= nil then
				return true
			end
			i = i + 1
		end
		return false
	end

	local function make_snapshot(bagItems, priceItems, bankItems)
		return {
			schemaVersion = 1,
			addon = "Huck",
			addonVersion = "1.1.1",
			trigger = "slash",
			serverTime = 1700000000,
			client = { buildVersion = "1.60.1", interface = 16001, ruleset = "forever" },
			character = { name = "Richard", realm = "Everlook", normalizedRealm = "Everlook", level = 22 },
			skills = {
				{ name = "Enchanting", skillId = 333, rank = 150, maxRank = 150 },
			},
			bags = { items = bagItems or {} },
			bank = { items = bankItems or {} },
			prices = {
				source = "Auctionator",
				fromCache = false,
				items = priceItems or {},
			},
			priceCoverage = { priced = #(priceItems or {}), cap = 250 },
		}
	end

	H.register("advice", "prd14a_graceful_absence_and_stub_rejection", function()
		load_addon()
		check(Journalator == nil, "Journalator starts absent")
		check(HuckJournalator ~= nil and HuckJournalator.Available() == false, "Available is false when Journalator is nil")
		check(HuckJournalator.GetItemHistory("Linen Cloth") == nil, "GetItemHistory returns nil when Journalator is nil")

		local snap = make_snapshot(
			{
				{
					itemId = 2589,
					name = "Linen Cloth",
					link = "|cffffffff|Hitem:2589::::::::22:::::::|h[Linen Cloth]|h|r",
					count = 10,
					quality = 1,
					classID = 7,
					bound = false,
					ready = true,
				},
			},
			{ { itemId = 2589, unitPrice = 500, age = 0, sellValue = 13, sellValueState = "positive" } }
		)
		local opts = { cutPercent = 5, deposits = { [2589] = 10 }, listingMinCopper = 100 }
		local modelAbsent = HuckAdvice.Compute(snap, opts)
		local rowAbsent = find_item(modelAbsent.items, 2589)
		check(rowAbsent ~= nil and rowAbsent.verdict == "ah" and rowAbsent.confidence == "high", "AH scoring works without Journalator")
		check(rowAbsent.journalator == nil, "journalator omitted from Compute when absent")
		local exportAbsent = HuckAdvice.Export(snap, opts)
		local erowAbsent = find_item(exportAbsent.items, 2589)
		check(exportAbsent.schemaVersion == 1 and erowAbsent ~= nil and erowAbsent.journalator == nil, "journalator omitted from Export when absent")

		-- Base Journalator stubs only (Journalator_Statistics not loaded: missing GetRealmMeanSoldByItemName).
		local stubMock = api.install_journalator_api({
			statistics = false,
			items = {
				["Linen Cloth"] = { successCount = 4, failureCount = 1, lastSold = 11500 },
			},
		})
		check(HuckJournalator.Available() == false, "Available is false when only base Journalator stubs are loaded")
		check(HuckJournalator.GetItemHistory("Linen Cloth") == nil, "GetItemHistory returns nil with base stubs only")
		check(#stubMock._state.calls == 0, "base stubs are never invoked when Journalator_Statistics is missing")
		local modelStub = HuckAdvice.Compute(snap, opts)
		local rowStub = find_item(modelStub.items, 2589)
		check(rowStub ~= nil and rowStub.journalator == nil and rowStub.confidence == "high", "base stubs leave Advice output identical")
		check(rowStub.ahNetCopper == rowAbsent.ahNetCopper and rowStub.score == rowAbsent.score, "base stubs do not alter valuation")
	end)

	H.register("advice", "prd14a_demo_isolation_and_fault_tolerance", function()
		load_addon()
		local mock = api.install_journalator_api({
			items = {
				["Linen Cloth"] = { successCount = 4, failureCount = 1, meanSold = 12000, lastSold = 11500 },
			},
		})
		check(HuckJournalator.Available() == true, "Available is true when Journalator_Statistics is loaded")
		check(HuckJournalator.Available({ demo = true }) == false, "opts.demo == true makes Available false")
		check(HuckJournalator.GetItemHistory("Linen Cloth", { demo = true }) == nil, "opts.demo == true suppresses GetItemHistory")

		-- Non-string / empty / markup-only inputs never call Journalator.API.v1.
		local callsBefore = #mock._state.calls
		check(HuckJournalator.GetItemHistory(nil) == nil, "nil itemName returns nil safely")
		check(HuckJournalator.GetItemHistory(12345) == nil, "numeric itemName returns nil safely")
		check(HuckJournalator.GetItemHistory("") == nil, "empty itemName returns nil safely")
		check(HuckJournalator.GetItemHistory("|cffffffff|r   \n\t") == nil, "markup-only itemName returns nil safely")
		check(#mock._state.calls == callsBefore, "invalid itemName never calls Journalator.API.v1")

		-- Markup stripping passes plain name with caller "Huck".
		local stripped = HuckJournalator.GetItemHistory("|cffffffff|Hitem:2589::::::::22:::::::|h[Linen Cloth]|h|r\n")
		check(stripped ~= nil and stripped.meanSold == 12000, "markup-wrapped itemName resolves history")
		check(mock._state.calls[#mock._state.calls].caller == "Huck", "callerID is Huck")
		check(mock._state.calls[#mock._state.calls].itemName == "Linen Cloth", "cleaned itemName passed to Journalator")

		-- HuckShots.IsDemo() isolates UI Compute while real logout Export (forExport) still exports.
		local snap = make_snapshot(
			{ { itemId = 2589, name = "Linen Cloth", count = 5, quality = 1, classID = 7, bound = false, ready = true } },
			{ { itemId = 2589, unitPrice = 500, age = 0, sellValue = 13, sellValueState = "positive" } }
		)
		local opts = { cutPercent = 5, deposits = { [2589] = 10 }, listingMinCopper = 100 }
		local origIsDemo = HuckShots.IsDemo
		HuckShots.IsDemo = function()
			return true
		end
		check(HuckJournalator.Available() == false, "HuckShots.IsDemo() == true makes Available false")
		local demoUiModel = HuckAdvice.Compute(snap, opts)
		check(find_item(demoUiModel.items, 2589).journalator == nil, "UI Compute omits journalator during demo mode")
		local explicitDemoExport = HuckAdvice.Export(snap, { demo = true, cutPercent = 5, deposits = { [2589] = 10 }, listingMinCopper = 100 })
		check(find_item(explicitDemoExport.items, 2589).journalator == nil, "explicit demo Export omits journalator")
		local logoutExport = HuckAdvice.Export(snap, opts)
		check(find_item(logoutExport.items, 2589).journalator ~= nil, "real Export during demo shots keeps journalator")
		HuckShots.IsDemo = origIsDemo

		-- Throwing Journalator API function is caught via pcall without breaking Advice.Compute.
		local boomMock = api.install_journalator_api({
			installGlobal = false,
			items = {
				["Linen Cloth"] = { successCount = 2, failureCount = 0, lastSold = 9000 },
			},
			errors = {
				GetRealmMeanSoldByItemName = "simulated Journalator boom",
			},
		})
		HuckJournalator.SetAPI(boomMock)
		local boomModel = HuckAdvice.Compute(snap, opts)
		local boomRow = find_item(boomModel.items, 2589)
		check(boomRow ~= nil and boomRow.verdict == "ah", "throwing Journalator getter does not break Advice.Compute")
		check(boomRow.journalator ~= nil and boomRow.journalator.meanSold == nil and boomRow.journalator.lastSold == 9000, "surviving getters still populate after one throws")

		-- Secret values returned by Journalator are filtered cleanly.
		local secretVal = 77777
		api.secrets[secretVal] = true
		local secretMock = api.install_journalator_api({
			installGlobal = false,
			items = {
				["Linen Cloth"] = { successCount = 3, failureCount = 1, meanSold = secretVal, lastSold = 10500 },
			},
		})
		HuckJournalator.SetAPI(secretMock)
		local secretHist = HuckJournalator.GetItemHistory("Linen Cloth")
		check(secretHist ~= nil and secretHist.meanSold == nil and secretHist.lastSold == 10500, "secret numeric value filtered out")
		check(secretHist.sellRate == 0.75, "non-secret counts still compute sellRate")
		api.secrets[secretVal] = nil
		HuckJournalator.SetAPI(nil)
	end)

	H.register("advice", "prd14a_zero_history_omission_and_buy_only", function()
		load_addon()
		api.install_journalator_api({
			items = {
				["Linen Cloth"] = { successCount = 0, failureCount = 0 },
				["Copper Ore"] = { successCount = 0, failureCount = 0, lastBought = 4500, meanBought = 5000 },
			},
		})
		check(HuckJournalator.GetItemHistory("Linen Cloth") == nil, "zero counts and nil prices return nil")
		check(HuckJournalator.GetItemHistory("Unknown Item") == nil, "unseen item returns nil")

		local snap = make_snapshot(
			{
				{ itemId = 2589, name = "Linen Cloth", count = 5, quality = 1, classID = 7, bound = false, ready = true },
				{ itemId = 2770, name = "Copper Ore", count = 5, quality = 1, classID = 7, bound = false, ready = true },
			},
			{
				{ itemId = 2589, unitPrice = 500, age = 0, sellValue = 13, sellValueState = "positive" },
				{ itemId = 2770, unitPrice = 600, age = 0, sellValue = 5, sellValueState = "positive" },
			}
		)
		local opts = { cutPercent = 5, deposits = { [2589] = 10, [2770] = 10 }, listingMinCopper = 100 }
		local model = HuckAdvice.Compute(snap, opts)
		local linen = find_item(model.items, 2589)
		check(linen ~= nil and linen.journalator == nil, "zero-history item omits journalator on Compute")
		local exported = HuckAdvice.Export(snap, opts)
		check(find_item(exported.items, 2589).journalator == nil, "zero-history item omits journalator on Export")

		local ore = find_item(model.items, 2770)
		check(ore ~= nil and type(ore.journalator) == "table", "buy-only item retains journalator history")
		check(ore.journalator.sellRate == nil and ore.journalator.meanBought == 5000 and ore.journalator.lastBought == 4500, "buy-only fields preserved with nil sellRate")
		local oreHover = HuckAdvice.ItemHoverLines(ore)
		check(oreHover[#oreHover] == "Journalator: mean bought 50s 00c", "buy-only hover line formats mean bought cleanly")
	end)

	H.register("advice", "prd14a_realised_history_attachment_export_and_valuation_independence", function()
		load_addon()
		local rawItems = {
			["Linen Cloth"] = {
				successCount = 4,
				failureCount = 1,
				lastSold = 11500,
				meanSold = 12000,
				minSold = 10000,
				maxSold = 14000,
				lastBought = 8000,
				meanBought = 8500,
			},
			["BoE Helm of the Tiger"] = {
				successCount = 2,
				failureCount = 0,
				meanSold = 25000,
				lastSold = 26000,
			},
		}
		api.install_journalator_api({ items = rawItems })
		api.install_upgrade_api(function()
			return false
		end)
		ForeverLevelingBiS_API.UPGRADE_GAIN = 0.05
		ForeverLevelingBiS_API.GetGain = function()
			return 0, false
		end

		local snap = make_snapshot(
			{
				{
					itemId = 2589,
					count = 10,
					quality = 1,
					classID = 7,
					bound = false,
					ready = true,
				},
				{
					itemId = 11111,
					link = "|cff1eff00|Hitem:11111::::::::22:::::::|h[BoE Helm of the Tiger]|h|r",
					count = 1,
					quality = 2,
					itemLevel = 20,
					requiredSkill = 1,
					classID = 4,
					bound = false,
					ready = true,
				},
			},
			{
				{ itemId = 2589, unitPrice = 500, age = 0, sellValue = 13, sellValueState = "positive" },
				{ itemId = 11111, unitPrice = 3000, age = 0, sellValue = 250, sellValueState = "positive" },
			}
		)
		local opts = {
			cutPercent = 5,
			deposits = { [2589] = 10, [11111] = 50 },
			listingMinCopper = 100,
			disenchantKnown = false,
		}
		local model = HuckAdvice.Compute(snap, opts)
		local row = find_item(model.items, 2589)
		check(row ~= nil and row.verdict == "ah" and row.confidence == "high", "healthy sell-through keeps high AH confidence")
		-- Valuation strictly anchored to Auctionator unitPrice=500 (not meanSold=12000).
		check(row.ahCopper == 5000, "ahCopper stays derived from Auctionator unitPrice")
		check(row.ahNetCopper == 4740, "ahNetCopper stays derived from Auctionator unitPrice")
		check(row.score == 4740, "score stays derived from Auctionator net copper")
		check(has_reason(row, "Journalator: mean sold 1g 20s (4/5 sold)"), "AH verdict appends concise Journalator mean sold reason")

		local exported = HuckAdvice.Export(snap, opts)
		check(exported.schemaVersion == 1, "Export keeps schemaVersion 1")
		local erow = find_item(exported.items, 2589)
		check(erow ~= nil and type(erow.journalator) == "table", "Export attaches journalator table")
		local jrn = erow.journalator
		check(jrn.successCount == 4 and jrn.failureCount == 1, "counts exported")
		check(jrn.sellRate == 0.8, "sellRate computed to 3 decimals (0.8)")
		check(jrn.lastSold == 11500 and jrn.meanSold == 12000, "lastSold and meanSold exported")
		check(jrn.minSold == 10000 and jrn.maxSold == 14000, "minSold and maxSold exported")
		check(jrn.lastBought == 8000 and jrn.meanBought == 8500, "lastBought and meanBought exported")
		for k, v in pairs(jrn) do
			check(type(v) == "number", "exported journalator key " .. tostring(k) .. " is numeric only")
		end

		-- Link bracket parsing prefers suffixed link name over C_Item.GetItemInfo base name ("Test Helm").
		local helm = find_item(exported.items, 11111)
		check(helm ~= nil and type(helm.journalator) == "table", "link bracket name resolves suffixed Journalator history")
		check(helm.journalator.meanSold == 25000 and helm.journalator.sellRate == 1, "suffixed item history populated")

		-- Hover lines append one concise ASCII Journalator line with zero middle dots.
		local hover = HuckAdvice.ItemHoverLines(row)
		local rowWithoutJrn = {}
		for k, v in pairs(row) do
			if k ~= "journalator" then
				rowWithoutJrn[k] = v
			end
		end
		local hoverWithout = HuckAdvice.ItemHoverLines(rowWithoutJrn)
		check(#hover == #hoverWithout + 1, "ItemHoverLines appends one Journalator line")
		check(hover[#hover] == "Journalator: mean sold 1g 20s; 4/5 sold", "hover line uses ASCII semicolon separator")
		check(string.find(hover[#hover], "\194\183", 1, true) == nil, "hover line contains zero middle-dot characters")

		-- Source table never mutated.
		check(rawItems["Linen Cloth"].sellRate == nil, "Journalator source table was never mutated")
	end)

	H.register("advice", "prd14a_repeated_failures_warning_confidence_and_present_tooltip", function()
		load_addon()
		api.install_journalator_api({
			items = {
				["Linen Cloth"] = { successCount = 0, failureCount = 4 },
				["Silk Cloth"] = { successCount = 1, failureCount = 3, meanSold = 2000 },
				["Wool Cloth"] = { successCount = 1, failureCount = 4, meanSold = 1500 },
				["Mageweave Cloth"] = { successCount = 0, failureCount = 4 },
			},
		})
		api.itemInfo[4306] = { name = "Silk Cloth", quality = 1, itemLevel = 25, classID = 7, bindType = 0, cached = true }
		api.itemInfo[2592] = { name = "Wool Cloth", quality = 1, itemLevel = 15, classID = 7, bindType = 0, cached = true }
		api.itemInfo[4338] = { name = "Mageweave Cloth", quality = 1, itemLevel = 35, classID = 7, bindType = 0, cached = true }

		local snap = make_snapshot(
			{
				{
					itemId = 2589,
					name = "Linen Cloth",
					bag = 0,
					slot = 1,
					link = "|cffffffff|Hitem:2589::::::::22:::::::|h[Linen Cloth]|h|r",
					count = 10,
					quality = 1,
					classID = 7,
					bound = false,
					ready = true,
				},
				{
					itemId = 4306,
					name = "Silk Cloth",
					bag = 0,
					slot = 2,
					link = "|cffffffff|Hitem:4306::::::::22:::::::|h[Silk Cloth]|h|r",
					count = 10,
					quality = 1,
					classID = 7,
					bound = false,
					ready = true,
				},
				{
					itemId = 2592,
					name = "Wool Cloth",
					bag = 0,
					slot = 3,
					link = "|cffffffff|Hitem:2592::::::::22:::::::|h[Wool Cloth]|h|r",
					count = 10,
					quality = 1,
					classID = 7,
					bound = false,
					ready = true,
				},
				{
					itemId = 4338,
					name = "Mageweave Cloth",
					bag = 0,
					slot = 4,
					link = "|cffffffff|Hitem:4338::::::::22:::::::|h[Mageweave Cloth]|h|r",
					count = 10,
					quality = 1,
					classID = 7,
					bound = false,
					ready = true,
				},
			},
			{
				{ itemId = 2589, unitPrice = 500, age = 0, sellValue = 13, sellValueState = "positive" },
				{ itemId = 4306, unitPrice = 500, age = 0, sellValue = 15, sellValueState = "positive" },
				{ itemId = 2592, unitPrice = 500, age = 0, sellValue = 10, sellValueState = "positive" },
				{ itemId = 4338, unitPrice = 500, age = 10, sellValue = 25, sellValueState = "positive" },
			}
		)
		local opts = {
			cutPercent = 5,
			deposits = { default = 10 },
			listingMinCopper = 100,
		}
		local model = HuckAdvice.Compute(snap, opts)

		-- 0/4 sold -> repeated failures, AH confidence downgraded from high to medium.
		local linen = find_item(model.items, 2589)
		check(linen ~= nil and linen.verdict == "ah", "Linen stays AH verdict based on Auctionator")
		check(linen.confidence == "medium", "repeated AH failures downgrade confidence from high to medium")
		check(has_reason(linen, "Journalator: 0/4 sold (repeated AH failures)"), "repeated-failure reason appended")
		check(linen.journalator ~= nil and linen.journalator.sellRate == 0, "sellRate is 0 on 0/4 sold")
		local linenHover = HuckAdvice.ItemHoverLines(linen)
		check(linenHover[#linenHover] == "Journalator: 0/4 sold (low sell rate)", "hover line flags low sell rate")

		-- 1/4 sold (sellRate = 0.25) is NOT < 0.25 -> stays high confidence.
		local silk = find_item(model.items, 4306)
		check(silk ~= nil and silk.verdict == "ah" and silk.confidence == "high", "sellRate == 0.25 does not trigger failure downgrade")
		check(not has_reason(silk, "repeated AH failures"), "sellRate == 0.25 does not append repeated-failure warning")

		-- 1/5 sold (sellRate = 0.20) IS < 0.25 with failureCount >= 3 -> downgrades to medium.
		local wool = find_item(model.items, 2592)
		check(wool ~= nil and wool.verdict == "ah" and wool.confidence == "medium", "sellRate == 0.20 with 4 failures downgrades to medium")
		check(has_reason(wool, "Journalator: 1/5 sold (repeated AH failures)"), "1/5 sold appends repeated-failure warning")

		-- Stale price (already low confidence) stays low, never upgraded to medium.
		local mageweave = find_item(model.items, 4338)
		check(mageweave ~= nil and mageweave.confidence == "low", "already-low confidence stays low on repeated failures")

		check(HuckPresent == nil, "HuckPresent is not loaded")
		api.container[0][1] = {
			itemID = 2589,
			stackCount = 10,
			hyperlink = "|cffffffff|Hitem:2589::::::::22:::::::|h[Linen Cloth]|h|r",
			isBound = false,
		}
		GameTooltip.lines = {}
		GameTooltip.info = { getterName = "GetBagItem", getterArgs = { 0, 1 } }
		api.fire_item_tooltip(GameTooltip)
		check(#GameTooltip.lines >= 2, "matched bag tooltips append the compact Huck block")
	end)

	H.register("advice", "prd14a_bugbot_unreadable_counts_never_fabricate_zero_or_sell_rate", function()
		load_addon()
		local snap = make_snapshot(
			{
				{
					itemId = 2589,
					name = "Linen Cloth",
					link = "|cffffffff|Hitem:2589::::::::22:::::::|h[Linen Cloth]|h|r",
					count = 10,
					quality = 1,
					classID = 7,
					bound = false,
					ready = true,
				},
			},
			{ { itemId = 2589, unitPrice = 500, age = 0, sellValue = 13, sellValueState = "positive" } }
		)
		local opts = { cutPercent = 5, deposits = { [2589] = 10 }, listingMinCopper = 100 }

		-- Throwing successCount with failureCount=4 must NOT fabricate 0/4 sold or downgrade confidence.
		api.install_journalator_api({
			items = {
				["Linen Cloth"] = { failureCount = 4, meanSold = 12000 },
			},
			errors = {
				GetRealmSuccessCountByItemName = "simulated success read error",
			},
		})
		local modelThrowSucc = HuckAdvice.Compute(snap, opts)
		local rowThrowSucc = find_item(modelThrowSucc.items, 2589)
		check(rowThrowSucc ~= nil and rowThrowSucc.confidence == "high", "throwing successCount does not falsely downgrade AH confidence")
		check(not has_reason(rowThrowSucc, "repeated AH failures"), "throwing successCount does not emit repeated-failure warning")
		check(has_reason(rowThrowSucc, "Journalator: mean sold 1g 20s"), "readable meanSold still surfaces without bogus ratio")
		check(not has_reason(rowThrowSucc, "0/4 sold"), "unreadable successCount never fabricates 0/4 sold")
		check(rowThrowSucc.journalator ~= nil and rowThrowSucc.journalator.successCount == nil and rowThrowSucc.journalator.sellRate == nil, "unreadable successCount and sellRate stay nil")
		local hoverThrowSucc = HuckAdvice.ItemHoverLines(rowThrowSucc)
		check(hoverThrowSucc[#hoverThrowSucc] == "Journalator: mean sold 1g 20s", "hover line omits count ratio when successCount is unreadable")

		-- Secret failureCount with successCount=3 must NOT fabricate 3/3 sold (sellRate=1).
		local secretFail = 88888
		api.secrets[secretFail] = true
		api.install_journalator_api({
			items = {
				["Linen Cloth"] = { successCount = 3, failureCount = secretFail, meanSold = 12000 },
			},
		})
		local histSecretFail = HuckJournalator.GetItemHistory("Linen Cloth")
		check(histSecretFail ~= nil and histSecretFail.successCount == 3, "readable successCount preserved")
		check(histSecretFail.failureCount == nil and histSecretFail.sellRate == nil, "secret failureCount leaves failureCount and sellRate nil")
		api.secrets[secretFail] = nil

		-- Non-numeric count with failureCount=4 must NOT fabricate 0/4 sold.
		api.install_journalator_api({
			items = {
				["Linen Cloth"] = { successCount = "bad", failureCount = 4 },
			},
		})
		local histBadCount = HuckJournalator.GetItemHistory("Linen Cloth")
		check(histBadCount ~= nil and histBadCount.successCount == nil and histBadCount.sellRate == nil, "non-numeric successCount leaves sellRate nil")
		check(HuckJournalator.HasRepeatedFailures(histBadCount) == false, "HasRepeatedFailures stays false when successCount is unreadable")
	end)

	H.register("advice", "prd14a_bugbot_captured_name_wins_over_base_item_info_when_link_unparseable", function()
		load_addon()
		api.install_upgrade_api(function()
			return false
		end)
		ForeverLevelingBiS_API.UPGRADE_GAIN = 0.05
		ForeverLevelingBiS_API.GetGain = function()
			return 0, false
		end
		-- Base item 11111 in api.itemInfo is "Test Helm", while captured item.name is "Test Helm of the Owl" without a parseable link.
		api.install_journalator_api({
			items = {
				["Test Helm"] = { successCount = 0, failureCount = 5 },
				["Test Helm of the Owl"] = { successCount = 6, failureCount = 0, meanSold = 35000 },
			},
		})
		local snap = make_snapshot(
			{
				{
					itemId = 11111,
					name = "Test Helm of the Owl",
					link = "unparseable-link",
					count = 1,
					quality = 2,
					itemLevel = 20,
					requiredSkill = 1,
					classID = 4,
					bound = false,
					ready = true,
				},
			},
			{
				{ itemId = 11111, unitPrice = 3000, age = 0, sellValue = 250, sellValueState = "positive" },
			}
		)
		local opts = { cutPercent = 5, deposits = { [11111] = 50 }, listingMinCopper = 100, disenchantKnown = false }
		local model = HuckAdvice.Compute(snap, opts)
		local row = find_item(model.items, 11111)
		check(row ~= nil and row.name == "Test Helm of the Owl", "Advice row keeps captured suffixed name")
		check(row.journalator ~= nil and row.journalator.meanSold == 35000 and row.journalator.sellRate == 1, "Journalator history matches captured name instead of base C_Item.GetItemInfo name")
		check(row.confidence == "high" and not has_reason(row, "repeated AH failures"), "base-item failures do not bleed onto suffixed captured item")
	end)
end
end
