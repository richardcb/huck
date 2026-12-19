return function(H)
	local api = H.api
	local root = H.root
	local check = H.check
	local read_file = H.read_file
	local load_addon = H.load_addon
	local load_probe = H.load_probe
	local reload_probe = H.reload_probe
	local latest = H.latest
	local validated_yield_table = H.validated_yield_table
	local ledger_contains = H.ledger_contains

local function load_disenchant_table()
	HuckDisenchantTable = nil
	api.reset()
	dofile(root .. "/Huck/DisenchantTable.lua")
end

local function ledger_records()
	if type(ForeverProbeDB) ~= "table" or type(ForeverProbeDB.ledger) ~= "table" then
		return {}
	end
	if type(ForeverProbeDB.ledger.records) ~= "table" then
		return {}
	end
	return ForeverProbeDB.ledger.records
end

H.register("probe", "widget_surface", function()
	api.reset()
	check(UIParent ~= nil, "UIParent mock exists")
	check(Minimap ~= nil, "Minimap mock exists")
	local window = CreateFrame("Frame", "DashWindow", UIParent)
	window:SetSize(400, 300)
	window:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	window:EnableMouse(true)
	window:SetMovable(true)
	window:RegisterForDrag("LeftButton")
	check(window:GetObjectType() == "Frame", "window is a Frame")
	check(window:GetWidth() == 400, "window width")
	local point, relativeTo = window:GetPoint(1)
	check(point == "CENTER", "window point")
	check(relativeTo == UIParent, "window parent point")
	local btn = CreateFrame("Button", "DashMinimap", Minimap)
	btn:SetSize(32, 32)
	btn:SetPoint("CENTER", Minimap, "CENTER", 8, -8)
	btn:RegisterForClicks("LeftButtonUp")
	check(btn:GetParent() == Minimap, "minimap button is parented to Minimap")
	check(btn:GetHeight() == 32, "minimap button size")
	local scroll = CreateFrame("ScrollFrame", nil, window)
	local child = CreateFrame("Frame", nil, scroll)
	scroll:SetScrollChild(child)
	scroll:SetVerticalScroll(12)
	check(scroll:GetScrollChild() == child, "scroll child")
	check(scroll:GetVerticalScroll() == 12, "vertical scroll offset")
	local slider = CreateFrame("Slider", nil, window)
	slider:SetMinMaxValues(0, 50)
	slider:SetValue(12)
	slider:SetOrientation("VERTICAL")
	check(slider:GetValue() == 12, "slider value")
	local line = window:CreateLine()
	line:SetStartPoint("BOTTOMLEFT", window)
	line:SetEndPoint("TOPRIGHT", window)
	line:SetThickness(2)
	check(line.thickness == 2, "line thickness")
	check(line.startPoint[1] == "BOTTOMLEFT", "line start point")
	check(#window.lines == 1, "line is pooled on the host frame")
	local fs = window:CreateFontString()
	fs:SetFont("Fonts\\ARIALN.TTF", 11, "")
	fs:SetText("Overview")
	check(fs:GetText() == "Overview", "font string text")
	local bare = window:CreateFontString()
	local ok, err = pcall(function()
		bare:SetText("Confirm")
	end)
	check(ok == false, "FontString:SetText without a font errors")
	check(type(err) == "string" and string.find(err, "Font not set", 1, true) ~= nil, "error is Font not set")
	window:Hide()
	check(window:IsShown() == false, "window hide")
end)

H.register("probe", "probe_widgets_and_observe", function()
	load_probe()
	check(type(SlashCmdList) == "table" and type(SlashCmdList.FPROBE) == "function", "probe slash is registered")
	SlashCmdList.FPROBE("")
	local snap = ForeverProbeDB.latest
	check(type(snap) == "table", "slash probe writes latest")
	if type(snap) ~= "table" then
		return
	end
	check(type(snap.widgets) == "table", "widgets section")
	check(snap.widgets.frames.Frame == true, "probe created a Frame")
	check(snap.widgets.frames.Button == true, "probe created a Button")
	check(snap.widgets.frames.ScrollFrame == true, "probe created a ScrollFrame")
	check(snap.widgets.minimap.nativeButton == true, "native minimap button succeeded")
	check(snap.widgets.selected.minimapButton == "native-button-on-minimap", "selected native minimap button")
	check(snap.widgets.scroll.setScrollChild == true, "scroll child succeeded")
	check(snap.widgets.selected.scroll == "native-scrollframe-slider", "selected native scrollframe")
	check(snap.widgets.lines.createLine == true, "CreateLine succeeded")
	check(snap.widgets.selected.lines == "frame-createline-pool", "selected CreateLine pool")
	check(snap.widgets.timers.after == true, "C_Timer.After is present")
	check(snap.widgets.timers.afterCallback == "scheduled", "timer callback scheduled")
	check(snap.widgets.selected.libraries == "none", "no UI library selected")
	check(snap.widgets.identity.unitGuidOk == true, "UnitGUID is callable")
	check(snap.widgets.identity.unitGuidSecret == false, "mock GUID is not secret")
	check(snap.widgets.identity.preferred == "unit-guid", "accessible GUID is the preferred identity")
	check(snap.widgets.identity.fallback == "realm-name-ruleset", "realm/name/ruleset remains the fallback")
	local fields = snap.fields
	local i = 1
	local guidSampleClean = true
	while i <= #fields do
		if fields[i].api == "UnitGUID" and fields[i].sample ~= nil and fields[i].sample ~= "<omitted>" then
			guidSampleClean = false
		end
		i = i + 1
	end
	check(guidSampleClean, "UnitGUID sample is omitted from persisted fields")
	local function contains_guid(value)
		if type(value) == "string" then
			return string.find(value, api.guid, 1, true) ~= nil
		end
		if type(value) == "table" then
			local k, v = next(value)
			while k ~= nil do
				if contains_guid(k) or contains_guid(v) then
					return true
				end
				k, v = next(value, k)
			end
		end
		return false
	end
	check(contains_guid(snap) == false, "slash snapshot does not persist UnitGUID")
	api.fire("PLAYER_MONEY")
	api.fire("PLAYER_XP_UPDATE")
	api.fire("PLAYER_LEVEL_UP", 23)
	api.fire("PLAYER_ENTERING_WORLD", false, true)
	api.flush()
	local log = ForeverProbeDB.observeLog
	check(type(log) == "table" and #log >= 4, "observe log recorded session events")
	local seen = {
		money = false,
		xp = false,
		level = false,
		reload = false,
		timer = false,
	}
	i = 1
	while i <= #log do
		local row = log[i]
		if row.event == "PLAYER_MONEY" then
			seen.money = true
			check(row.money == api.money, "PLAYER_MONEY samples GetMoney")
		elseif row.event == "PLAYER_XP_UPDATE" then
			seen.xp = true
			check(row.xp == api.xp, "PLAYER_XP_UPDATE samples UnitXP")
			check(row.level == api.level, "PLAYER_XP_UPDATE samples UnitLevel")
		elseif row.event == "PLAYER_LEVEL_UP" then
			seen.level = true
			check(row.extra ~= nil and row.extra.eventLevel == 23, "PLAYER_LEVEL_UP keeps event level")
			check(row.level == api.level, "PLAYER_LEVEL_UP also samples UnitLevel")
		elseif row.event == "PLAYER_ENTERING_WORLD" then
			if row.extra and row.extra.isReloadingUi == true and row.extra.isInitialLogin == false then
				seen.reload = true
			end
		elseif row.event == "timer_fired" then
			seen.timer = true
		end
		i = i + 1
	end
	check(seen.money, "observe log has PLAYER_MONEY")
	check(seen.xp, "observe log has PLAYER_XP_UPDATE")
	check(seen.level, "observe log has PLAYER_LEVEL_UP")
	check(seen.reload, "observe log has reload flags")
	check(seen.timer, "C_Timer.After callback ran")
	check(type(snap.character) == "table" and snap.character.name == "Richard", "character probe still runs")
end)

H.register("probe", "disenchant_table_lookup", function()
	load_disenchant_table()
	local lib = HuckDisenchantTable
	check(type(lib) == "table", "disenchant table module loaded")
	check(lib.SCHEMA_VERSION == 1, "disenchant schema version 1")
	check(lib.TABLE_VERSION == "2", "disenchant table version 2")
	check(lib.DISENCHANT_SPELL_ID == 13262, "disenchant spell id")
	check(lib.ENCHANTING_SKILL_ID == 333, "enchanting skill id")
	local described = lib.Describe()
	check(described.provenance.status == "likely", "shipped table is a likely estimate, not validated")
	check(described.yieldBandCount == 48, "shipped table has the 48 seeded bands")
	check(described.client.interface == 16001, "table is for Forever interface 16001")

	local pending = lib.Classify({ quality = 2, classID = 4, itemLevel = 20, ready = false })
	check(pending.reason == "pending", "uncached metadata stays pending")
	check(pending.eligibility == "pending", "pending is not a candidate")

	local failed = lib.Classify({ quality = 2, classID = 4, itemLevel = 20, ready = true, failed = true })
	check(failed.reason == "failed_item_data", "failed metadata uses a specific reason")
	local failedLoad = lib.Classify({ quality = 2, classID = 4, itemLevel = 20, ready = true, failed = true, failReason = "failed_load" })
	check(failedLoad.reason == "failed_load", "load failure keeps its specific reason")

	local white = lib.Classify({ quality = 1, classID = 2, itemLevel = 40, ready = true })
	check(white.reason == "ineligible_quality", "item level on a white item does not prove eligibility")
	check(white.eligibility == "blocked", "white items are blocked")

	local recipe = lib.Classify({ quality = 2, classID = 9, itemLevel = 20, ready = true })
	check(recipe.reason == "ineligible_class", "non weapon/armor class is ineligible")

	local noLevel = lib.Classify({ quality = 2, classID = 4, ready = true })
	check(noLevel.reason == "ineligible_no_item_level", "green armor without item level is not eligible")

	local green = lib.Classify({ quality = 2, classID = 4, itemLevel = 20, ready = true })
	check(green.eligibility == "eligible", "green armor is eligible")
	check(green.reason == "eligible", "shipped table covers green armor at item level 20")
	check(green.yieldStatus == "likely", "a seeded band is a likely estimate, never validated")
	check(#lib.Yields({ quality = 2, classID = 4, itemLevel = 20, ready = true }) == 3, "item level 16-20 armor has three possible materials")
	local uncovered = lib.Classify({ quality = 2, classID = 4, itemLevel = 4, ready = true })
	check(uncovered.reason == "no_coverage" and uncovered.eligibility == "candidate", "an item level below the table has no coverage")
	local skill = lib.SkillRequired(20)
	check(skill == 1, "candidate skill band for ilvl 20")
	local skill2 = lib.SkillRequired(25)
	check(skill2 == 25, "candidate skill band for ilvl 25")
	check(lib.SkillRequired(99) == nil, "item level outside bands has no skill requirement")

	local ok, why = lib.Compatible({ interface = 99999 })
	check(ok == false, "other client interface is incompatible")
	check(why == "unsupported_client", "incompatible client reason")
	local mismatch = lib.Classify({ quality = 2, classID = 4, itemLevel = 20, ready = true }, nil, { interface = 11500 })
	check(mismatch.reason == "unsupported_client", "classify reports unsupported client")

	local fixture = validated_yield_table()
	local covered = lib.Classify({ quality = 2, classID = 4, itemLevel = 18, ready = true, enchantingSkill = 1 }, fixture, { interface = 16001 }, "pvp")
	check(covered.eligibility == "eligible", "validated band can be eligible")
	check(covered.yieldStatus == "validated", "validated yields are exported")
	check(#covered.yields == 3, "three yield outcomes")
	check(covered.yields[1].itemId == 10940, "first yield item id")
	check(covered.yields[1].min == 1, "yield min quantity")
	check(covered.yields[1].max == 2, "yield max quantity")
	check(covered.yields[1].chance == 0.75, "yield probability")
	local gated = lib.Classify({ quality = 2, classID = 4, itemLevel = 18, ready = true, enchantingSkill = 0 }, fixture, { interface = 16001 }, "pvp")
	check(gated.reason == "skill_gated", "low enchanting skill gates a validated band")
	local ruleset = lib.Classify({ quality = 2, classID = 4, itemLevel = 18, ready = true, enchantingSkill = 1 }, fixture, { interface = 16001 }, "rp")
	check(ruleset.reason == "unsupported_ruleset", "ruleset mismatch is blocked")
	local versioned = {
		schemaVersion = 1,
		tableVersion = "9",
		client = fixture.client,
		provenance = fixture.provenance,
		eligibility = fixture.eligibility,
		skillBands = fixture.skillBands,
		yieldBands = fixture.yieldBands,
	}
	local ver = lib.Classify({ quality = 2, classID = 4, itemLevel = 18, ready = true }, versioned, { interface = 16001 })
	check(ver.reason == "version_mismatch", "table version mismatch is blocked")
	local boundary = lib.Classify({ quality = 2, classID = 4, itemLevel = 21, ready = true, enchantingSkill = 25 }, fixture, { interface = 16001 }, "pvp")
	check(boundary.reason == "no_coverage", "item level above the validated band has no coverage")
	local badChance = {
		schemaVersion = 1,
		tableVersion = "2",
		client = fixture.client,
		provenance = fixture.provenance,
		eligibility = fixture.eligibility,
		skillBands = fixture.skillBands,
		yieldBands = {
			{
				quality = 2,
				classId = 4,
				itemLevelMin = 1,
				itemLevelMax = 20,
				status = "validated",
				outcomes = { { itemId = 10940, min = 1, max = 2, chance = 1.5 } },
			},
		},
	}
	local invalidYield = lib.Classify({ quality = 2, classID = 4, itemLevel = 18, ready = true, enchantingSkill = 1 }, badChance, { interface = 16001 })
	check(invalidYield.reason == "no_coverage", "invalid yield probabilities are not coverage")
end)

H.register("probe", "probe_disenchant_item_data", function()
	load_probe()
	check(type(ForeverProbeDisenchant) == "table", "disenchant probe module loaded")
	check(ForeverProbeDisenchant.IsOptIn() == false, "disenchant stays idle until opt-in")
	SlashCmdList.FPROBE("")
	check(ForeverProbeDisenchant.IsOptIn() == false, "bare /fprobe does not opt in disenchant")

	api.skills = {
		{ isHeader = true, name = "Professions" },
		{ isHeader = false, skillID = 333, name = "Enchanting", rank = 75, maxRank = 300 },
	}
	api.knownSpells[13262] = true
	api.container[0][2] = {
		itemID = 22222,
		stackCount = 1,
		quality = 2,
		hyperlink = "item:22222",
		isBound = false,
	}
	api.itemInfo[22222] = {
		name = "Uncached Green Shoulders",
		quality = 2,
		itemLevel = 18,
		classID = 4,
		subclassID = 1,
		cached = false,
	}
	api.container[0][3] = {
		itemID = 44444,
		stackCount = 1,
		quality = 2,
		hyperlink = "item:44444",
		isBound = false,
	}
	api.itemInfo[44444] = {
		name = "Still Uncached Bracers",
		quality = 2,
		itemLevel = 16,
		classID = 4,
		subclassID = 1,
		cached = false,
	}

	SlashCmdList.FPROBE("disenchant")
	check(ForeverProbeDisenchant.IsOptIn() == true, "slash disenchant opts in")
	local db = ForeverProbeDB.disenchant
	check(type(db) == "table", "opt-in writes disenchant table")
	check(db.schemaVersion == 1, "probe disenchant schema version")
	check(db.tableStatus == "unvalidated", "probe records unvalidated table")
	check(db.tableValidated == false, "probe does not claim validation")
	check(db.enchantingPresent == true, "enchanting skill is observed")
	check(db.enchantingSkill == 75, "enchanting rank")
	check(db.disenchantKnown == true, "disenchant spell known")
	check(type(db.itemCount) == "number" and db.itemCount >= 3, "bags and equipment are scanned")
	check(db.coveredCount == 0, "no validated coverage yet")

	local function find_item(itemId)
		local i = 1
		while i <= #db.items do
			if db.items[i].itemId == itemId then
				return db.items[i]
			end
			i = i + 1
		end
		return nil
	end
	local cloth = find_item(2589)
	check(cloth ~= nil and cloth.reason == "ineligible_quality", "linen is not disenchantable")
	local helm = find_item(11111)
	check(helm ~= nil and helm.eligibility == "eligible", "green helm is eligible")
	check(helm.itemLevel == 20, "helm item level from GetItemInfo")
	check(helm.classID == 4, "helm class is armor")
	check(helm.bound == true, "equipped helm bound flag")
	local weapon = find_item(1700)
	check(weapon ~= nil and weapon.eligibility == "eligible", "blue weapon is eligible")
	check(weapon.itemLevel == 25, "weapon item level")
	check(weapon.classID == 2, "weapon class")
	local pending = find_item(22222)
	check(pending ~= nil and pending.ready ~= true, "uncached item stays pending")
	check(pending.reason == "pending", "uncached reason is pending")
	local stillPending = find_item(44444)
	check(stillPending ~= nil and stillPending.ready ~= true, "second uncached item stays pending")
	check(#api.itemLoads >= 2, "RequestLoadItemDataByID was used")
	check(api.itemLoads[1] == 22222, "uncached id was requested")
	check(#api.spellCasts == 0, "probe never casts disenchant")

	local function api_named(name)
		local i = 1
		while i <= #db.apis do
			if db.apis[i].name == name then
				return db.apis[i]
			end
			i = i + 1
		end
		return nil
	end
	local itemLevelApi = api_named("GetItemInfo.itemLevel")
	check(itemLevelApi ~= nil and itemLevelApi.present == true, "item level comes from scanned gear")

	local genBefore = db.scanGeneration
	check(type(genBefore) == "number" and genBefore >= 1, "scan generation is persisted")
	api.itemInfo[22222].cached = true
	reload_probe()
	check(ForeverProbeDisenchant.IsOptIn() == false, "lua state after reload has not restored yet")
	api.fire("PLAYER_ENTERING_WORLD", false, true)
	check(ForeverProbeDisenchant.IsOptIn() == true, "reload restores disenchant opt-in")
	check(ForeverProbeDB.disenchant.scanGeneration == genBefore, "reload keeps the persisted scan generation")
	pending = find_item(22222)
	check(pending.ready == true, "restore re-reads GetItemInfo for already-cached items")
	check(pending.eligibility == "eligible", "loaded green armor becomes eligible")
	check(pending.itemLevel == 18, "loaded item level")
	check(pending.bound == false, "bag green is unbound")
	stillPending = find_item(44444)
	check(stillPending ~= nil and stillPending.ready ~= true, "still-uncached item stays pending after reload")
	api.itemInfo[44444].cached = true
	api.fire("GET_ITEM_INFO_RECEIVED", 44444, true)
	stillPending = find_item(44444)
	check(stillPending.ready == true, "GET_ITEM_INFO_RECEIVED after reload marks remaining pending items ready")

	C_Item.IsItemDataCachedByID = nil
	api.itemInfo[55555] = {
		name = "Instant Only Spaulders",
		quality = 2,
		itemLevel = 17,
		classID = 4,
		subclassID = 1,
		cached = false,
	}
	api.container[0][4] = {
		itemID = 55555,
		stackCount = 1,
		quality = 2,
		hyperlink = "item:55555",
		isBound = false,
	}
	local loadsBefore = #api.itemLoads
	ForeverProbeDisenchant.Scan()
	local instantOnly = find_item(55555)
	check(instantOnly ~= nil and instantOnly.ready ~= true, "instant class without GetItemInfo stays pending")
	check(instantOnly.reason == "pending", "missing cache API still waits for full item data")
	check(#api.itemLoads == loadsBefore + 1, "RequestLoad still runs without IsItemDataCachedByID")
	api.itemInfo[55555].cached = true
	api.fire("GET_ITEM_INFO_RECEIVED", 55555, true)
	instantOnly = find_item(55555)
	check(instantOnly.ready == true, "later GET_ITEM_INFO_RECEIVED fills instant-only pending rows")
	check(instantOnly.itemLevel == 17, "full load supplies item level")

	api.itemInfo[11111].cached = false
	ForeverProbeDisenchant.Scan()
	itemLevelApi = api_named("GetItemInfo.itemLevel")
	check(itemLevelApi ~= nil and itemLevelApi.present == true, "item-level API uses scanned gear, not item 11111")
	check(find_item(1700) ~= nil and find_item(1700).itemLevel == 25, "equipped weapon still has item level")

	local chatHasName = false
	local m = 1
	while m <= #api.messages do
		if string.find(api.messages[m], "Test Helm", 1, true) or string.find(api.messages[m], "Uncached", 1, true) then
			chatHasName = true
		end
		if string.find(api.messages[m], "Player-1-", 1, true) then
			chatHasName = true
		end
		m = m + 1
	end
	check(chatHasName == false, "chat does not print item names or GUIDs")

	api.itemInfo[33333] = {
		name = "Failed Dagger",
		quality = 2,
		itemLevel = 16,
		classID = 2,
		cached = false,
	}
	api.container[0][3] = {
		itemID = 33333,
		stackCount = 1,
		quality = 2,
		hyperlink = "item:33333",
		isBound = false,
	}
	ForeverProbeDisenchant.Scan()
	local failed = find_item(33333)
	check(failed ~= nil and failed.ready ~= true, "new uncached item starts pending")
	api.fire("GET_ITEM_INFO_RECEIVED", 33333, false)
	failed = find_item(33333)
	check(failed.failed == true, "unsuccessful item data load is failed")
	check(failed.reason == "failed_load", "load failure uses failed_load")

	local snap = ForeverProbeDisenchant.Snapshot()
	check(snap.items[1].name == nil, "watcher snapshot omits item names")
	check(snap.items[1].link == nil, "watcher snapshot omits links")
	check(type(snap.itemCount) == "number", "derived itemCount is exported")
	check(snap.itemCount == snap.readyCount + snap.pendingCount + snap.failedCount, "lua counts are consistent")

	local source = read_file(root .. "/ForeverProbe/Disenchant.lua")
	check(string.find(source, "CastSpell", 1, true) == nil, "probe source does not cast spells")
	check(string.find(source, "UseAction", 1, true) == nil, "probe source does not use actions")
	check(string.find(source, "PickupContainerItem", 1, true) == nil, "probe source does not pick up items")

	C_Item.RequestLoadItemDataByID = nil
	C_Item.IsItemDataCachedByID = nil
	GetDetailedItemLevelInfo = nil
	SlashCmdList.FPROBE("disenchant")
	local missing = false
	local u = 1
	while ForeverProbeDB.disenchant.unavailable[u] ~= nil do
		if ForeverProbeDB.disenchant.unavailable[u] == "C_Item.RequestLoadItemDataByID" then
			missing = true
		end
		u = u + 1
	end
	check(missing, "missing item APIs are listed")

	SlashCmdList.FPROBE("disenchant off")
	check(ForeverProbeDisenchant.IsOptIn() == false, "disenchant off stops capture")
end)

H.register("probe", "probe_disenchant_forever_item_apis", function()
	load_probe()
	api.apply_forever_item_api_shape()
	api.skills = {
		{ isHeader = true, name = "Professions" },
		{ isHeader = false, skillID = 333, name = "Enchanting", rank = 103, maxRank = 150 },
	}
	api.knownSpells[13262] = true
	api.itemInfo[12345] = {
		name = "Broken Sword",
		quality = 0,
		itemLevel = 1,
		classID = 2,
		subclassID = 7,
		cached = true,
	}
	api.container[0][2] = {
		itemID = 12345,
		stackCount = 1,
		quality = 0,
		hyperlink = "item:12345",
		isBound = false,
	}

	SlashCmdList.FPROBE("disenchant")
	local db = ForeverProbeDB.disenchant
	check(type(db) == "table", "forever-shaped opt-in writes disenchant")
	check(db.enchantingSkill == 103, "enchanting rank from C_SkillInfo")
	check(db.enchantingSkillMax == 150, "enchanting max rank")
	check(db.disenchantKnown == true, "Disenchant known via IsSpellKnown")
	check(db.disenchantSpellApi == "IsSpellKnown", "Forever uses global IsSpellKnown")
	check(db.ruleset == "pvp", "ruleset is pvp")
	check(db.failedCount == 0, "missing global GetItemInfo is not a scan failure")
	check(db.readyCount ~= nil and db.readyCount >= 3, "C_Item path marks cached items ready")
	check(db.pendingCount == 0, "cached Forever items are not left pending")

	local function api_named(name)
		local i = 1
		while i <= #db.apis do
			if db.apis[i].name == name then
				return db.apis[i]
			end
			i = i + 1
		end
		return nil
	end
	local function present(name)
		local row = api_named(name)
		return row ~= nil and row.present == true
	end
	local function absent(name)
		local row = api_named(name)
		return row ~= nil and row.present == false
	end
	check(absent("GetItemInfo"), "Forever lacks global GetItemInfo")
	check(absent("GetItemInfoInstant"), "Forever lacks global GetItemInfoInstant")
	check(absent("GetDetailedItemLevelInfo"), "Forever lacks GetDetailedItemLevelInfo")
	check(absent("C_Item.GetItemInfo"), "Forever lacks C_Item.GetItemInfo")
	check(absent("C_Spell.IsSpellKnown"), "Forever lacks C_Spell.IsSpellKnown")
	check(present("C_Item.GetItemInfoInstant"), "Forever has C_Item.GetItemInfoInstant")
	check(present("C_Item.IsItemDataCachedByID"), "Forever has IsItemDataCachedByID")
	check(present("C_Item.RequestLoadItemDataByID"), "Forever has RequestLoadItemDataByID")
	check(present("C_Item.GetItemQualityByID"), "Forever has GetItemQualityByID")
	check(present("C_Item.GetItemInventoryTypeByID"), "Forever has GetItemInventoryTypeByID")
	check(present("C_Item.GetCurrentItemLevel"), "Forever has GetCurrentItemLevel")
	check(present("ItemLocation.CreateFromBagAndSlot"), "Forever has CreateFromBagAndSlot")
	check(present("C_Container.GetContainerItemInfo"), "Forever has GetContainerItemInfo")
	check(present("C_Spell.GetSpellInfo"), "Forever has C_Spell.GetSpellInfo")
	check(present("C_SkillInfo.GetSkillLineInfo"), "Forever has GetSkillLineInfo")
	check(present("IsSpellKnown"), "Forever has IsSpellKnown")
	check(present("GET_ITEM_INFO_RECEIVED"), "GET_ITEM_INFO_RECEIVED is registered")
	check(present("C_Item.GetCurrentItemLevel.observed"), "item level was observed via C_Item")
	check(api_named("GetItemInfo.itemLevel") == nil, "does not claim GetItemInfo.itemLevel when the global is missing")

	local function find_item(itemId)
		local i = 1
		while i <= #db.items do
			if db.items[i].itemId == itemId then
				return db.items[i]
			end
			i = i + 1
		end
		return nil
	end
	local linen = find_item(2589)
	check(linen ~= nil and linen.ready == true, "linen is ready without GetItemInfo")
	check(linen.itemLevel == 5, "linen item level from GetCurrentItemLevel")
	check(linen.quality == 1, "linen quality from C_Item")
	check(linen.classID == 7, "linen class from C_Item.GetItemInfoInstant")
	check(linen.reason == "ineligible_quality", "white cloth is ineligible_quality not failed")
	local poor = find_item(12345)
	check(poor ~= nil and poor.ready == true, "poor weapon is ready")
	check(poor.quality == 0, "quality 0 is recorded")
	check(poor.itemLevel == 1, "poor item level is recorded")
	check(poor.reason == "ineligible_quality", "poor quality is ineligible not failed")
	local helm = find_item(11111)
	check(helm ~= nil and helm.ready == true, "equipped helm is ready")
	check(helm.failed ~= true, "missing GetItemInfo does not fail the helm")
	check(helm.itemLevel == 20, "helm item level from GetCurrentItemLevel")
	check(helm.classID == 4, "helm classID")
	check(helm.subclassID == 1, "helm subclassID")
	check(helm.quality == 2, "helm quality")
	check(helm.bound == true, "helm bound")
	check(helm.eligibility == "eligible", "green helm is eligible")
	local weapon = find_item(1700)
	check(weapon ~= nil and weapon.ready == true, "equipped weapon is ready")
	check(weapon.itemLevel == 25, "weapon item level from GetCurrentItemLevel")
	check(weapon.quality == 3, "blue quality is recorded")
	check(weapon.classID == 2, "weapon classID")
	check(weapon.eligibility == "eligible", "blue weapon is eligible")

	local i = 1
	while i <= #db.items do
		check(db.items[i].reason ~= "failed", "no generic failed reason")
		check(type(db.items[i].itemLevel) == "number", "every scanned item has item level")
		i = i + 1
	end

	api.itemInfo[77777] = {
		name = "Uncached Equipped Helm",
		quality = 2,
		itemLevel = 22,
		classID = 4,
		subclassID = 1,
		cached = false,
		currentItemLevel = true,
	}
	api.inventory[1] = "item:77777"
	api.inventoryBound[1] = true
	local loadsBefore = #api.itemLoads
	ForeverProbeDisenchant.Scan()
	local uncachedGear = find_item(77777)
	check(uncachedGear ~= nil and uncachedGear.ready ~= true, "item level without quality stays pending")
	check(uncachedGear.reason == "pending", "uncached equipped gear waits for quality")
	check(uncachedGear.itemLevel == 22, "GetCurrentItemLevel is stored while pending")
	check(uncachedGear.eligibility ~= "candidate", "missing quality is not a candidate")
	check(#api.itemLoads > loadsBefore, "RequestLoad still runs when quality is missing")
	api.fire("GET_ITEM_INFO_RECEIVED", 77777, true)
	uncachedGear = find_item(77777)
	check(uncachedGear.ready ~= true, "GET_ITEM_INFO_RECEIVED without quality stays pending")
	check(uncachedGear.eligibility ~= "candidate", "event path does not skip quality checks")
	api.itemInfo[77777].cached = true
	api.fire("GET_ITEM_INFO_RECEIVED", 77777, true)
	uncachedGear = find_item(77777)
	check(uncachedGear.ready == true, "GET_ITEM_INFO_RECEIVED fills quality after item level")
	check(uncachedGear.quality == 2, "quality arrives from C_Item after load")
	check(uncachedGear.eligibility == "eligible", "equipped green becomes eligible once quality is known")

	SlashCmdList.FPROBE("disenchant off")
end)

H.register("probe", "probe_disenchant_keeps_equipped_when_bags_full", function()
	load_probe()
	api.numSlots[0] = 40
	api.container[0] = {}
	local i = 1
	while i <= 40 do
		local itemId = 30000 + i
		api.itemInfo[itemId] = {
			name = "Bag Filler",
			quality = 1,
			itemLevel = 1,
			classID = 7,
			subclassID = 0,
			cached = true,
		}
		api.container[0][i] = {
			itemID = itemId,
			stackCount = 1,
			quality = 1,
			hyperlink = "item:" .. itemId,
			isBound = false,
		}
		i = i + 1
	end
	SlashCmdList.FPROBE("disenchant")
	local db = ForeverProbeDB.disenchant
	local function find_item(itemId)
		local n = 1
		while n <= #db.items do
			if db.items[n].itemId == itemId then
				return db.items[n]
			end
			n = n + 1
		end
		return nil
	end
	local helm = find_item(11111)
	local weapon = find_item(1700)
	check(helm ~= nil, "equipped helm is kept when bags fill the cap")
	check(weapon ~= nil, "equipped weapon is kept when bags fill the cap")
	check(helm.location == "equipped:HEADSLOT", "helm stays an equipped row")
	check(weapon.location == "equipped:MAINHANDSLOT", "weapon stays an equipped row")
	check(helm.itemLevel == 20, "helm item level is unchanged")
	check(weapon.itemLevel == 25, "weapon item level is unchanged")
	check(db.truncated == true, "overflow bags still mark truncated")
	check(db.itemCount == 40, "item cap stays 40")
	SlashCmdList.FPROBE("disenchant off")
end)

H.register("probe", "probe_scroll_child_not_attached", function()
	load_probe()
	api.ignoreScrollChild = true
	SlashCmdList.FPROBE("")
	local snap = ForeverProbeDB.latest
	check(type(snap) == "table" and type(snap.widgets) == "table", "detached scroll still writes widgets")
	if type(snap) ~= "table" or type(snap.widgets) ~= "table" then
		return
	end
	check(snap.widgets.scroll.setScrollChild == false, "silent SetScrollChild miss is not success")
	check(snap.widgets.selected.scroll == "unavailable", "selected scroll is unavailable when the child did not attach")
end)

H.register("probe", "probe_ledger_evidence", function()
	load_probe()
	api.money = 10000
	api.fire("CHAT_MSG_MONEY", "You loot 5 Copper from Alice.")
	api.money = 10005
	api.fire("PLAYER_MONEY")
	api.flush()
	check(#ledger_records() == 0, "ledger stays idle until opt-in")

	SlashCmdList.FPROBE("ledger")
	check(ForeverProbeLedger.IsOptIn() == true, "slash ledger opts in")
	check(type(ForeverProbeDB.ledger) == "table", "opt-in writes ledger table")

	api.fire("CHAT_MSG_MONEY", "You loot 1 Silver.")
	api.money = 10105
	api.fire("PLAYER_MONEY")
	api.flush()
	local loot = ledger_records()[#ledger_records()]
	check(loot ~= nil and loot.source == "loot", "chat money matching a gain is loot")
	check(loot.copper == 100, "loot copper is the signed GetMoney delta")
	check(loot.confidence == "high", "matching chat money is high confidence")
	check(loot.coalesced == true, "loot plus money is coalesced")
	check(ledger_contains(ForeverProbeDB.ledger, "You loot") == false, "chat text is not stored")
	check(ledger_contains(ForeverProbeDB.ledger, "Alice") == false, "chat names are not stored")

	api.fire("CHAT_MSG_MONEY", "You loot 5 Copper.")
	api.fire("CHAT_MSG_MONEY", "You loot 5 Copper.")
	api.money = 10110
	api.fire("PLAYER_MONEY")
	api.flush()
	local dup = ledger_records()[#ledger_records()]
	check(dup.source == "loot", "duplicate chat money still maps to loot")
	check(dup.copper == 5, "duplicate evidence keeps one signed delta")
	check(dup.evidenceCount >= 2, "duplicate evidence increments evidenceCount")
	check(dup.coalesced == true, "duplicate evidence is coalesced")

	local beforeDelay = #ledger_records()
	api.money = 10120
	api.fire("PLAYER_MONEY")
	api.flush()
	local delayed = ledger_records()[#ledger_records()]
	check(delayed.source == "unknown", "money without evidence is unknown")
	api.fire("CHAT_MSG_MONEY", "You loot 10 Copper.")
	api.flush()
	check(#ledger_records() == beforeDelay + 1, "delayed chat money does not add a second row")
	check(ledger_records()[#ledger_records()].source == "unknown", "delayed evidence does not reattribute")

	api.repairCost = 250
	api.canRepair = true
	api.fire("MERCHANT_SHOW")
	api.money = 9870
	api.fire("PLAYER_MONEY")
	api.flush()
	local repair = ledger_records()[#ledger_records()]
	check(repair.source == "repair", "repair cost matching a spend is repair")
	check(repair.copper == -250, "repair copper is negative")
	check(repair.confidence == "high", "repair cost match is high confidence")

	api.repairCost = 0
	api.canRepair = false
	api.buyback = { { name = "Short Sword", price = 80, quantity = 1 } }
	api.fire("MERCHANT_SHOW")
	api.money = 9950
	api.fire("PLAYER_MONEY")
	api.flush()
	local sale = ledger_records()[#ledger_records()]
	check(sale.source == "vendor_sale", "buyback price matching a gain is vendor_sale")
	check(sale.copper == 80, "vendor sale copper is positive")
	check(ledger_contains(ForeverProbeDB.ledger, "Short Sword") == false, "buyback names are not stored")

	api.buyback = {}
	api.fire("MERCHANT_SHOW")
	api.money = 9900
	api.fire("PLAYER_MONEY")
	api.flush()
	local buy = ledger_records()[#ledger_records()]
	check(buy.source == "purchase", "merchant spend without repair is purchase")
	check(buy.copper == -50, "purchase copper is negative")

	api.fire("MERCHANT_CLOSED")
	api.fire("QUEST_TURNED_IN", 55, 10, 40)
	api.money = 9940
	api.fire("PLAYER_MONEY")
	api.flush()
	local quest = ledger_records()[#ledger_records()]
	check(quest.source == "quest", "quest money matching a gain is quest")
	check(quest.copper == 40, "quest copper matches the event payload")

	api.fire("MERCHANT_SHOW")
	api.fire("QUEST_TURNED_IN", 56, 0, 70)
	api.money = 10010
	api.fire("PLAYER_MONEY")
	api.flush()
	local mixed = ledger_records()[#ledger_records()]
	check(mixed.source == "unknown", "merchant plus quest for the same delta stays unknown")
	check(mixed.confidence == "low", "ambiguous sources are low confidence")
	api.fire("MERCHANT_CLOSED")

	api.inbox = {
		{ sender = "Bob", subject = "hello there", money = 200, wasReturned = true },
	}
	api.fire("MAIL_SHOW")
	api.fire("MAIL_INBOX_UPDATE")
	api.money = 10210
	api.fire("PLAYER_MONEY")
	api.flush()
	local refund = ledger_records()[#ledger_records()]
	check(refund.source == "transfer_refund", "returned inbox money is transfer_refund")
	check(refund.copper == 200, "refund copper matches inbox money")
	check(ledger_contains(ForeverProbeDB.ledger, "Bob") == false, "mail sender is not stored")
	check(ledger_contains(ForeverProbeDB.ledger, "hello there") == false, "mail subject is not stored")

	api.inbox = { { sender = "Auction House", subject = "Auction successful", money = 500 } }
	api.fire("AUCTION_HOUSE_SHOW")
	api.fire("MAIL_INBOX_UPDATE")
	api.money = 10710
	api.fire("PLAYER_MONEY")
	api.flush()
	local ah = ledger_records()[#ledger_records()]
	check(ah.source == "auction", "AH open plus inbox money is auction")
	check(ledger_contains(ForeverProbeDB.ledger, "Auction House") == false, "AH mail sender is not stored")
	check(ledger_contains(ForeverProbeDB.ledger, "Auction successful") == false, "AH mail subject is not stored")
	api.fire("AUCTION_HOUSE_CLOSED")

	api.inbox = { { sender = "Alice", money = 0, cod = 75 } }
	api.fire("MAIL_INBOX_UPDATE")
	api.money = 10635
	api.fire("PLAYER_MONEY")
	api.flush()
	local cod = ledger_records()[#ledger_records()]
	check(cod.source == "transfer_refund", "COD amount matching a spend is transfer_refund")
	check(cod.copper == -75, "COD copper is negative")
	check(ledger_contains(ForeverProbeDB.ledger, "Alice") == false, "COD sender is not stored")

	local beforeCoalesce = #ledger_records()
	api.money = 10645
	api.fire("PLAYER_MONEY")
	api.money = 10650
	api.fire("PLAYER_MONEY")
	api.flush()
	check(#ledger_records() == beforeCoalesce + 1, "two PLAYER_MONEY events coalesce to one row")
	local coalesced = ledger_records()[#ledger_records()]
	check(coalesced.copper == 15, "coalesced row uses the net signed delta")
	check(coalesced.coalesced == true, "multiple money events set coalesced")
	check(coalesced.moneyEventCount == 2, "moneyEventCount tracks coalesced PLAYER_MONEY")

	api.repairCost = 180
	api.canRepair = true
	api.fire("MERCHANT_SHOW")
	api.repairCost = 0
	api.money = 10470
	api.fire("PLAYER_MONEY")
	api.flush()
	local repairAfter = ledger_records()[#ledger_records()]
	check(repairAfter.source == "repair", "repair still matches after GetRepairAllCost is 0")
	check(repairAfter.copper == -180, "post-spend repair copper is the window cost")
	api.fire("MERCHANT_CLOSED")

	api.repairCost = 0
	api.canRepair = false
	api.fire("MERCHANT_SHOW")
	api.money = 10420
	api.fire("PLAYER_MONEY")
	api.fire("MERCHANT_CLOSED")
	api.flush()
	local closedPurchase = ledger_records()[#ledger_records()]
	check(closedPurchase.source == "purchase", "merchant close inside coalesce still purchase")
	check(closedPurchase.copper == -50, "closed-window purchase copper")

	api.inbox = { { sender = "Bob", money = 90, wasReturned = true } }
	api.fire("MAIL_SHOW")
	api.fire("MAIL_INBOX_UPDATE")
	api.fire("MAIL_CLOSED")
	api.money = 10510
	api.fire("PLAYER_MONEY")
	api.flush()
	local stale = ledger_records()[#ledger_records()]
	check(stale.source == "unknown", "stale inbox gold after MAIL_CLOSED is unknown")
	check(stale.copper == 90, "stale inbox copper still recorded as the delta")

	api.inbox = {
		{
			sender = "Auction House",
			subject = "Auction successful",
			money = 400,
			invoiceType = "seller",
			itemName = "Linen Cloth",
			playerName = "Buyer",
		},
	}
	api.fire("MAIL_SHOW")
	api.money = 10910
	api.fire("PLAYER_MONEY")
	api.flush()
	local ahMail = ledger_records()[#ledger_records()]
	check(ahMail.source == "auction", "seller invoice mail with AH closed is auction")
	check(ahMail.copper == 400, "auction mail copper matches invoice money")
	check(ledger_contains(ForeverProbeDB.ledger, "Linen Cloth") == false, "invoice item name is not stored")
	check(ledger_contains(ForeverProbeDB.ledger, "Buyer") == false, "invoice player name is not stored")
	api.fire("MAIL_CLOSED")

	api.inbox = { { sender = "Carol", money = 40 } }
	api.fire("MAIL_SHOW")
	api.inbox = {
		{ sender = "Carol", money = 40 },
		{ sender = "Dave", money = 80 },
	}
	api.fire("MAIL_INBOX_UPDATE")
	api.money = 11030
	api.fire("PLAYER_MONEY")
	api.flush()
	local grown = ledger_records()[#ledger_records()]
	check(grown.source == "transfer_refund", "later inbox snapshot matching the take is transfer_refund")
	check(grown.copper == 120, "grown inbox copper is the later total")
	api.fire("MAIL_CLOSED")

	api.inbox = {
		{ sender = "Auction House", money = 25, invoiceType = "seller" },
	}
	api.fire("MAIL_SHOW")
	api.inbox = {
		{ sender = "Auction House", money = 25, invoiceType = "seller" },
		{ sender = "Auction House", money = 90, invoiceType = "seller", itemName = "Wool Cloth", playerName = "Other" },
	}
	api.fire("MAIL_INBOX_UPDATE")
	api.money = 11145
	api.fire("PLAYER_MONEY")
	api.flush()
	local grownAh = ledger_records()[#ledger_records()]
	check(grownAh.source == "auction", "later seller invoice snapshot matching the take is auction")
	check(grownAh.copper == 115, "grown auction copper is the later invoice total")
	check(ledger_contains(ForeverProbeDB.ledger, "Wool Cloth") == false, "later invoice item name is not stored")
	check(ledger_contains(ForeverProbeDB.ledger, "Other") == false, "later invoice player name is not stored")
	api.fire("MAIL_CLOSED")

	api.fire("CHAT_MSG_MONEY", "You loot 5 Copper.")
	api.fire("CHAT_MSG_MONEY", "You loot 12 Copper.")
	api.money = 11162
	api.fire("PLAYER_MONEY")
	api.flush()
	local summed = ledger_records()[#ledger_records()]
	check(summed.source == "loot", "sum of chat money in the window matches loot")
	check(summed.copper == 17, "coalesced loot copper is the net delta")

	local db = ForeverProbeDB.ledger
	check(type(db.observedDeltaCopper) == "number", "lua writes observedDeltaCopper")
	check(db.attributedCopper + db.unknownCopper == db.observedDeltaCopper, "attributed plus unknown equals observed")
	check(db.complete == true, "no gap means complete reconciliation")

	local chat = table.concat(api.messages, "\n")
	check(string.find(chat, "10105", 1, true) == nil, "chat does not print copper amounts")
	check(string.find(chat, "Alice", 1, true) == nil, "chat does not print counterpart names")

	load_probe()
	local GetRepairAllCostSaved = GetRepairAllCost
	GetRepairAllCost = nil
	SlashCmdList.FPROBE("ledger")
	local missing = false
	local u = 1
	while ForeverProbeDB.ledger.unavailable[u] ~= nil do
		if ForeverProbeDB.ledger.unavailable[u] == "GetRepairAllCost" then
			missing = true
		end
		u = u + 1
	end
	check(missing, "missing GetRepairAllCost is recorded as unavailable")
	GetRepairAllCost = GetRepairAllCostSaved
	SlashCmdList.FPROBE("ledger off")
	check(ForeverProbeLedger.IsOptIn() == false, "ledger off stops capture")
end)

do
local function test_disenchant_seed_is_well_formed()
	load_addon()
	local lib = HuckDisenchantTable
	local seen = {}
	local covered = 0
	-- Walk every quality, class and item level the table could cover and check each band once.
	local qualities = { 2, 3, 4 }
	local classes = { 2, 4 }
	local q = 1
	while q <= #qualities do
		local c = 1
		while c <= #classes do
			local level = 1
			while level <= 80 do
				local result = lib.Classify({ quality = qualities[q], classID = classes[c], itemLevel = level, ready = true })
				if result.yieldStatus == "likely" then
					covered = covered + 1
					local total = 0
					local i = 1
					while i <= #result.yields do
						local row = result.yields[i]
						total = total + row.chance
						check(row.min >= 1 and row.max >= row.min, "seeded quantities are a real range")
						check(type(row.itemId) == "number" and row.itemId > 0, "seeded materials have item ids")
						i = i + 1
					end
					local key = qualities[q] .. ":" .. classes[c] .. ":" .. level
					if seen[key] ~= true and (total < 0.999 or total > 1.001) then
						check(false, "chances at " .. key .. " sum to " .. tostring(total))
					end
					seen[key] = true
				end
				check(result.yieldStatus ~= "validated", "no seeded band claims to be validated")
				level = level + 1
			end
			c = c + 1
		end
		q = q + 1
	end
	check(covered > 300, "the seed covers the levelling range for every quality and class")
	local armor = lib.Classify({ quality = 2, classID = 4, itemLevel = 33, ready = true })
	check(armor.yields[1].itemId == 11083 and armor.yields[1].chance == 0.75, "item level 31-35 green armor is mostly Soul Dust")
	local weapon = lib.Classify({ quality = 2, classID = 2, itemLevel = 33, ready = true })
	check(weapon.yields[2].itemId == 11134 and weapon.yields[2].chance == 0.75, "item level 31-35 green weapons are mostly Lesser Mystic Essence")
	local rare = lib.Classify({ quality = 3, classID = 4, itemLevel = 28, ready = true })
	check(#rare.yields == 1 and rare.yields[1].itemId == 11084, "an item level 26-30 rare gives a Large Glimmering Shard")
	local gated = lib.Classify({ quality = 2, classID = 4, itemLevel = 43, ready = true, enchantingSkill = 103 })
	check(gated.reason == "skill_gated", "the public skill breakpoints still gate a likely band")
end

H.register("probe", "disenchant_seed_is_well_formed", test_disenchant_seed_is_well_formed)
end

do
local function test_disenchant_materials_are_priced_for_likely_bands()
	load_addon()
	local lib = HuckDisenchantTable
	-- Item level 18 green armor: Strange Dust, Greater Magic Essence, Small Glimmering Shard.
	local ids = lib.MaterialIds({ { itemId = 4304, quality = 2, classID = 4, itemLevel = 18 } })
	local want = { [10940] = true, [10939] = true, [10978] = true }
	check(#ids == 3, "a seeded band asks for prices of its three materials")
	local i = 1
	while i <= #ids do
		check(want[ids[i]] == true, "material " .. tostring(ids[i]) .. " belongs to the item level 16-20 armor band")
		i = i + 1
	end
	check(#lib.MaterialIds({ { itemId = 2589, quality = 1, classID = 7, itemLevel = 5 } }) == 0, "trade goods ask for no materials")
	check(#lib.MaterialIds({ { itemId = 4304, quality = 2, classID = 4, itemLevel = 4 } }) == 0, "an item outside the table asks for none")

	-- End to end: a green in the bags makes the snapshot look up its materials' prices.
	api.install_auctionator()
	api.itemInfo[4304] = { name = "Green Cap", quality = 2, itemLevel = 18, classID = 4 }
	api.container[0] = api.container[0] or {}
	api.container[0][3] = { itemID = 4304, stackCount = 1, quality = 2, hyperlink = "item:4304", isBound = false }
	api.auctionPrices[10940] = 100
	api.auctionAges[10940] = 0
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local priced = {}
	local rows = latest().prices and latest().prices.items or {}
	i = 1
	while i <= #rows do
		priced[rows[i].itemId] = true
		i = i + 1
	end
	check(priced[10940] == true, "the snapshot's price lookup includes Strange Dust for the green in the bags")
	check(priced[10939] == true and priced[10978] == true, "and the other two materials of its band")
end

H.register("probe", "disenchant_materials_are_priced_for_likely_bands", test_disenchant_materials_are_priced_for_likely_bands)
end
end
