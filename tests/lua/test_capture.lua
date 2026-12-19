return function(H)
	local api = H.api
	local root = H.root
	local addon_path = H.addon_path
	local probe_path = H.probe_path
	local check = H.check
	local read_file = H.read_file
	local toc_lua_files = H.toc_lua_files
	local load_lua_folder = H.load_lua_folder
	local load_addon = H.load_addon
	local reload_addon = H.reload_addon
	local tel_role = H.tel_role
	local latest = H.latest
	local selected_snapshot = H.selected_snapshot
	local telemetry_snapshot_count = H.telemetry_snapshot_count
	local ledger_export_stamp = H.ledger_export_stamp
	local history_count = H.history_count
	local has_item = H.has_item
	local find_equip = H.find_equip
	local dense_len = H.dense_len
	local check_dense = H.check_dense
	local group_named = H.group_named
	local rep_named = H.rep_named
	local matching_bank_cache = H.matching_bank_cache
	local open_bank = H.open_bank
	local close_bank = H.close_bank
	local find_price = H.find_price
	local recipe_named = H.recipe_named
	local click = H.click
	local drive_shots = H.drive_shots

local function count_keys(tbl)
	if type(tbl) ~= "table" then
		return 0
	end
	local n = 0
	for _ in pairs(tbl) do
		n = n + 1
	end
	return n
end

local function second_bank_tab()
	Enum.BagIndex.CharacterBankTab_2 = 7
	api.purchasedTabIDs = { 6, 7 }
	api.numPurchasedTabs = 2
	api.numSlots[7] = 4
	api.container[7] = {
		[1] = {
			itemID = 3333,
			stackCount = 1,
			quality = 1,
			hyperlink = "item:3333",
			isBound = false,
		},
	}
end

local function assert_copied_cache(snap, cache, message)
	check(snap.bank.scanned == false, message .. ": scanned is false")
	check(snap.bank.fromCache == true, message .. ": fromCache is true")
	check(snap.bank.openAtScan == false, message .. ": openAtScan is false")
	check(snap.bank.cachedAt == cache.cachedAt, message .. ": copied cachedAt")
	check(snap.bank.cachedServerTime == cache.cachedServerTime, message .. ": copied cachedServerTime")
	check(has_item(snap.bank.items, cache.items[1].itemId), message .. ": copied cache item")
	check(has_item(snap.bank.items, 1111) == false, message .. ": live partial rows are omitted")
	check(HuckDB.bankCache.items[1].itemId == cache.items[1].itemId, message .. ": saved cache is unchanged")
	check(HuckDB.bankCache.cachedServerTime == cache.cachedServerTime, message .. ": saved cache time is unchanged")
end

local function cached_section(snap, name)
	if type(snap) ~= "table" or type(snap.cachedSections) ~= "table" then
		return nil
	end
	local i = 1
	while i <= #snap.cachedSections do
		if snap.cachedSections[i].section == name then
			return snap.cachedSections[i]
		end
		i = i + 1
	end
	return nil
end

local function find_bag_item(items, itemId, slot)
	if type(items) ~= "table" then
		return nil
	end
	local i = 1
	while i <= #items do
		local row = items[i]
		if row.itemId == itemId and (slot == nil or row.slot == slot) then
			return row
		end
		i = i + 1
	end
	return nil
end

local function bag_has(items, itemId)
	if type(items) ~= "table" then
		return false
	end
	local i = 1
	while i <= #items do
		if items[i].itemId == itemId then
			return true
		end
		i = i + 1
	end
	return false
end

H.register("capture", "privacy", function()
	local forbidden = {
		"ChatFrame",
		"SendChatMessage",
		"C_FriendList",
		"C_BattleNet",
		"CombatLog",
		"BNGet",
		"GuildRoster",
		'UnitName("target")',
		"UnitName('target')",
		'UnitName("party',
		"UnitName('party",
		'UnitName("raid',
		"UnitName('raid",
	}
	local files = {
		{ path = addon_path, label = "Huck.lua" },
		{ path = root .. "/Huck/Telemetry.lua", label = "Telemetry.lua" },
		{ path = root .. "/Huck/LedgerCapture.lua", label = "LedgerCapture.lua" },
		{ path = root .. "/Huck/ItemMetadata.lua", label = "ItemMetadata.lua" },
		{ path = root .. "/Huck/Chart.lua", label = "Chart.lua" },
		{ path = root .. "/Huck/Capture.lua", label = "Capture.lua" },
		{ path = root .. "/Huck/Overview.lua", label = "Overview.lua" },
		{ path = root .. "/Huck/Items.lua", label = "Items.lua" },
		{ path = root .. "/Huck/Ledger.lua", label = "Ledger.lua" },
		{ path = root .. "/Huck/Advice.lua", label = "Advice.lua" },
		{ path = root .. "/Huck/Dashboard.lua", label = "Dashboard.lua" },
		{ path = root .. "/Huck/DisenchantTable.lua", label = "DisenchantTable.lua" },
	}
	if read_file(root .. "/ForeverProbe/ForeverProbe.toc") ~= nil then
		files[#files + 1] = { path = probe_path, label = "ForeverProbe.lua" }
		files[#files + 1] = { path = root .. "/ForeverProbe/Disenchant.lua", label = "Disenchant.lua" }
	end
	local f = 1
	while f <= #files do
		local path = files[f].path
		local label = files[f].label
		local text = read_file(path)
		check(type(text) == "string", label .. " exists")
		if type(text) == "string" then
			local i = 1
			while i <= #forbidden do
				local pattern = forbidden[i]
				check(string.find(text, pattern, 1, true) == nil, label .. " forbidden pattern absent: " .. pattern)
				i = i + 1
			end
		end
		f = f + 1
	end
end)

H.register("capture", "events", function()
	load_addon()
	local required = {
		"PLAYER_LOGIN",
		"PLAYER_ENTERING_WORLD",
		"PLAYER_LOGOUT",
		"ZONE_CHANGED_NEW_AREA",
		"BANKFRAME_OPENED",
		"BANKFRAME_CLOSED",
		"PLAYERBANKSLOTS_CHANGED",
		"PLAYER_REGEN_DISABLED",
		"PLAYER_REGEN_ENABLED",
	}
	local i = 1
	while i <= #required do
		check(api.registered[required[i]] == true, "registers " .. required[i])
		i = i + 1
	end
	check(api.registered.BANK_TABS_CHANGED == true, "registers BANK_TABS_CHANGED")
	check(api.registered.TRADE_SKILL_SHOW == true, "registers TRADE_SKILL_SHOW")
	check(api.registered.TRADE_SKILL_CLOSE == true, "registers TRADE_SKILL_CLOSE")
	check(api.registered.TRADE_SKILL_UPDATE == true, "registers TRADE_SKILL_UPDATE")
	check(api.registered.CRAFT_SHOW == true, "registers CRAFT_SHOW")
	check(api.registered.CRAFT_CLOSE == true, "registers CRAFT_CLOSE")
	check(api.registered.CRAFT_UPDATE == true, "registers CRAFT_UPDATE")
	check(api.registered.BAG_UPDATE ~= true, "does not register BAG_UPDATE")
	api.fire("BAG_UPDATE")
	api.flush()
	check(latest() == nil, "BAG_UPDATE does not write a snapshot")
end)

H.register("capture", "shape", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	check(latest() == nil, "login waits for the zone text before writing")
	api.flush()
	local snap = latest()
	check(type(snap) == "table", "login writes a snapshot after the delay")
	if type(snap) ~= "table" then
		return
	end
	check(HuckDB.schemaVersion == 1, "root schemaVersion is 1")
	check(snap.schemaVersion == 1, "snapshot schemaVersion is 1")
	check(snap.addon == "Huck", "addon name")
	check(snap.addonVersion == "1.1.1", "addon version")
	check(snap.trigger == "login", "login trigger")
	check(snap.capturedAt == os.date("!%Y-%m-%dT%H:%M:%SZ", api.serverTime), "capturedAt is UTC")
	check(snap.serverTime == api.serverTime, "serverTime")
	check(snap.fields == nil, "no fields")
	check(snap.eventLog == nil, "no eventLog on the snapshot")
	check(snap.summary == nil, "no summary")
	check(snap.warnings == nil, "no warnings")
	check(snap.apiOkCount == nil, "no apiOkCount")
	check(HuckDB.eventLog == nil, "no eventLog on the root")
	check(HuckDB.latest == HuckDB.history[#HuckDB.history], "latest is the last history entry")
	check(type(snap.client) == "table", "client section")
	check(type(snap.character) == "table", "character section")
	check(type(snap.location) == "table", "location section")
	check(type(snap.equipment) == "table", "equipment section")
	check(type(snap.bags) == "table", "bags section")
	check(type(snap.bank) == "table", "bank section")
	check(type(snap.skills) == "table", "skills section")
	check(type(snap.quests) == "table", "quests section")
	check(type(snap.talents) == "table", "talents section")
	check(type(snap.reputations) == "table", "reputations section")
	check(type(snap.recipes) == "table", "recipes section")
	check(type(snap.completedQuests) == "table", "completed quests section")

	check(snap.client.version == "1.60.1", "client version")
	check(snap.client.build == "70938", "client build")
	check(snap.client.interface == 16001, "client interface")
	check(snap.client.projectId == 18, "project id")
	check(snap.client.camelotConstant == 18, "camelot constant")
	check(snap.client.isCamelot == true, "isCamelot")
	check(snap.client.ruleset == "pvp", "ruleset")

	check(snap.character.name == "Richard", "character name")
	check(snap.character.realm == "Everlook", "realm")
	check(snap.character.normalizedRealm == "Everlook", "normalized realm")
	check(snap.character.unitRealm == "Everlook", "unit realm")
	check(snap.character.level == 22, "level")
	check(snap.character.xp == 100, "xp")
	check(snap.character.xpMax == 20000, "xpMax")
	check(snap.character.restedXp == 50, "restedXp")
	check(snap.character.money == 12345, "money")
	check(snap.character.race == "Night Elf", "race")
	check(snap.character.raceFile == "NightElf", "raceFile")
	check(snap.character.raceID == 4, "raceID")
	check(snap.character.className == "Rogue", "className")
	check(snap.character.class == "ROGUE", "class")
	check(snap.character.classID == 4, "classID")

	check(snap.location.zone == "Stormwind City", "zone")
	check(snap.location.subzone == "Trade District", "subzone")
	check(snap.location.inInstance == false, "not in instance")
	check(snap.location.uiMapId == 84, "uiMapId")
	check(snap.location.mapName == "Stormwind City", "mapName")
	check(snap.location.x == 0.4, "x")
	check(snap.location.y == 0.6, "y")

	local head = find_equip(snap.equipment, 1)
	check(head ~= nil and head.itemId == 11111 and head.link == "item:11111", "head item")
	check(head.bound == true, "head is soulbound")
	check(head.itemLevel == 20, "head itemLevel")
	check(head.requiredSkill == 1, "head requiredSkill from itemLevel")
	check(head.classID == 4, "head classID")
	check(head.ready == true, "cached head is ready")
	local weapon = find_equip(snap.equipment, 16)
	check(weapon ~= nil and weapon.slotName == "MAINHANDSLOT" and weapon.itemId == 1700, "weapon item")
	check(weapon.bound == true, "weapon is soulbound")
	check(weapon.itemLevel == 25, "weapon itemLevel")
	check(weapon.requiredSkill == 25, "weapon requiredSkill from itemLevel 25")
	check(weapon.classID == 2, "weapon classID")
	check(weapon.ready == true, "cached weapon is ready")
	check_dense(snap.equipment, "equipment")
	check_dense(snap.skills, "skills")
	check_dense(snap.quests, "quests")
	check_dense(snap.reputations, "reputations")
	check_dense(snap.bags.items, "bags.items")
	check_dense(HuckDB.history, "history")
	check(type(snap.wealth.equipment) == "table", "wealth.equipment is a group table")
	check(dense_len(snap.wealth.equipment) == nil or dense_len(snap.wealth.equipment) == 0, "wealth.equipment is not a list")

	check(snap.bags.bagSlotCounts.Backpack.numSlots == 4, "backpack slot count")
	check(has_item(snap.bags.items, 2589), "backpack item")
	check(snap.bags.items[1].bound == false, "unbound bag item keeps false")
	check(snap.bags.items[1].count == 20, "bag stack count")
	check(snap.bags.items[1].itemLevel == 5, "linen itemLevel")
	check(snap.bags.items[1].requiredSkill == 1, "linen requiredSkill from itemLevel")
	check(snap.bags.items[1].classID == 7, "linen classID")
	check(snap.bags.items[1].ready == true, "cached linen is ready")

	check(#snap.skills == 1, "skill headers are skipped")
	check(snap.skills[1].name == "Lockpicking", "skill name")
	check(snap.skills[1].skillId == 633, "skill id")
	check(type(snap.professions) == "table", "professions section is exported")
	check(#snap.professions.primary == 0, "lockpicking is not a primary profession")
	check(#snap.professions.secondary == 0, "lockpicking is not a secondary profession")
	check(snap.professions.recipeCount == 0, "no profession recipes on the default snapshot")
	check(type(snap.characterProgress) == "table", "characterProgress section is exported")
	check(type(snap.characterProgress.reputations) == "table", "characterProgress reputations is a table")
	check(type(snap.characterProgress.quests) == "table", "characterProgress quests is a table")
	check(snap.characterProgress.reputations.cap == 400, "reputation cap is 400")
	check(snap.characterProgress.quests.cap == 4000, "completed quest cap is 4000")
	check(snap.characterProgress.quests.activeCount == 1, "one active quest is exported")
	check(snap.characterProgress.quests.completedCount == 3, "completed count is from lua")
	check(snap.characterProgress.quests.truncated == false, "three completed ids are not truncated")
	check(snap.skills[1].modifier == 0, "skill modifier keeps zero")
	check(snap.skills[1].parentSkillLineID == 0, "parent skill id keeps zero")

	check(#snap.quests == 1, "quest headers are skipped")
	check(snap.quests[1].questId == 500, "quest id")
	check(snap.quests[1].isComplete == true, "quest complete")
	check(snap.quests[1].isFailed == false, "quest failed keeps false")
	check(snap.quests[1].objectives[1].text == "Pick a pocket", "quest objective text")
	check(snap.quests[1].objectives[1].have == 1, "quest objective have")
	check(snap.quests[1].objectives[1].need == 1, "quest objective need")
	check(snap.quests[1].objectives[1].finished == true, "quest objective finished")

	check(snap.talents.activeSpecGroup == 1, "active spec group")
	check(snap.talents.combatConfigId == 4242, "combat config")
	check(snap.talents.activeConfigId == 4242, "active config")
	check(snap.talents.classTalents == nil, "class talents omitted when it matches combat")
	check(snap.talents.combat.importString == api.importString, "import string is kept in full")
	check(#snap.talents.combat.importString == 400, "import string length")
	check(snap.talents.combat.configInfo.usesSharedActionBars == false, "config info keeps false")
	check(snap.talents.combat.configInfo.treeIDs[1] == 77, "config tree id")
	check(snap.talents.combat.trees[1].treeId == 77, "tree id")
	check(snap.talents.combat.trees[1].info.titleText == "Rogue", "tree title")
	check(snap.talents.combat.trees[1].nodeCount == 2, "node count")
	check(snap.talents.combat.trees[1].purchasedCount == 1, "purchased count")
	check(snap.talents.combat.trees[1].currency[1].spent == 16, "tree currency spent")
	check(#snap.talents.combat.nodes == 1, "only purchased nodes")
	check(snap.talents.combat.nodes[1].nodeId == 1002, "purchased node id")
	check(snap.talents.combat.nodes[1].rank == 2, "node rank")
	check(snap.talents.combat.nodes[1].maxRank == 3, "node max rank")
	check(snap.talents.combat.nodes[1].entryId == 900, "node entry")
	check(snap.talents.combat.nodes[1].definitionId == 800, "node definition")
	check(snap.talents.combat.nodes[1].spellId == 1752, "node spell")
	check(snap.talents.combat.nodes[1].name == "Sinister Strike", "purchased node name")
	check(snap.talents.spec == "Combat", "talents spec")
	check(snap.talents.loadoutName == "Combat", "talents loadout name")
	check(snap.talents.combat.spec == "Combat", "combat spec")
	check(snap.talents.combat.loadoutName == "Combat", "combat loadout name")
	check(#snap.talents.combat.breakdown == 1, "breakdown lists purchased nodes")
	check(snap.talents.combat.breakdown[1].name == "Sinister Strike", "breakdown name")
	check(snap.talents.combat.breakdown[1].rank == 2, "breakdown rank")
	check(snap.talents.combat.breakdown[1].maxRank == 3, "breakdown max rank")
	check(snap.talents.combat.breakdown[1].spellId == 1752, "breakdown spell")
	check(group_named(snap.talents.combat.groups, "Assassination") ~= nil, "assassination group")
	check(group_named(snap.talents.combat.groups, "Combat") ~= nil, "combat group")
	check(group_named(snap.talents.combat.groups, "Subtlety") ~= nil, "subtlety group")
	local combatGroup = group_named(snap.talents.combat.groups, "Combat")
	check(combatGroup ~= nil and combatGroup.currencyInfos[1].spent == 16, "combat group currency")
	check(snap.talents.combat.trees[1].groupDisplay[2].displayName == "Combat", "group display on the tree")

	check(rep_named(snap.reputations, "Ignore") ~= nil, "headers are included")
	check(rep_named(snap.reputations, "Alliance") ~= nil, "expanded headers are included")
	check(rep_named(snap.reputations, "Ironforge") ~= nil, "collapsed group children are included")
	check(rep_named(snap.reputations, "City") ~= nil, "header with reputation is kept")
	check(rep_named(snap.reputations, "Stormwind") ~= nil, "faction reputation")
	check(rep_named(snap.reputations, "Stormwind").factionId == 72, "faction id")
	check(rep_named(snap.reputations, "Stormwind").standing == 3000, "current standing")
	check(rep_named(snap.reputations, "Stormwind").max == 9000, "standing max")
	check(rep_named(snap.reputations, "Stormwind").standingLabel == "Friendly", "standing label")
	check(rep_named(snap.reputations, "City").standingLabel == "Neutral", "header standing label")
	check(api.factions[1].isCollapsed == true, "collapsed headers are restored after the scan")
	check(snap.completedQuests.fromCache == false, "completed quests are live")
	check(snap.completedQuests.count == 3, "completed quest count")
	check(#snap.completedQuests.ids == 3, "completed quest ids")
	check(snap.completedQuests.ids[1] == 6 and snap.completedQuests.ids[3] == 8, "completed quest id values")
	check(snap.completedQuests.truncated == nil, "completed quests are not truncated")
	check(snap.recipes.scanned == false, "closed trade skill does not scan")
	check(snap.recipes.fromCache == false, "closed trade skill with no cache is live empty")
	check(#snap.recipes.items == 0, "no recipes until the window is open")
	check(snap.prices == nil, "no prices without Auctionator")
	check(type(snap.priceCoverage) == "table", "price coverage is present without Auctionator")
	check(snap.priceCoverage.providerPresent == false, "coverage records missing provider")
	check(snap.priceCoverage.queried == 0, "no IDs queried without Auctionator")
	check(snap.priceCoverage.unpriced == 3, "owned rows are unpriced without Auctionator")
	check(snap.priceCoverage.staleAfterDays == 7, "stale threshold is seven days")
	check(type(snap.wealth) == "table", "wealth section")
	check(snap.wealth.gold == 12345, "wealth gold is liquid money")
	check(snap.wealth.itemsValue == 0, "wealth items are unpriced without Auctionator")
	check(snap.wealth.total == 12345, "wealth total is gold without prices")
	check(snap.wealth.priced == 0, "no priced items without Auctionator")
	check(snap.wealth.unpriced == 3, "bag and equipment items are unpriced")
	check(snap.wealth.equipment.boundCount == 2, "equipment is counted as soulbound")
	check(snap.wealth.bank.fromCache == false, "closed bank with no cache is not fromCache")
	check(#api.messages == 0, "login does not print a slash line")
end)

H.register("capture", "secret_money", function()
	load_addon()
	api.secrets[api.money] = true
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local snap = latest()
	check(type(snap) == "table", "secret money still writes a snapshot")
	if type(snap) ~= "table" then
		return
	end
	check(snap.character.money == nil, "secret money is omitted")
	check(snap.character.name == "Richard", "other character fields remain")
	check(snap.wealth.gold == nil, "wealth omits missing cash")
	check(snap.wealth.incomplete == true, "missing cash makes wealth incomplete")
end)

H.register("capture", "instance_zone", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	check(latest().trigger == "login", "baseline login snapshot")
	check(latest().location.zone == "Stormwind City", "baseline zone")
	local before = history_count()
	api.inInstance = true
	api.instanceType = "party"
	api.fire("PLAYER_ENTERING_WORLD", false, false)
	check(history_count() == before, "PEW instance edge does not write a snapshot")
	api.fire("ZONE_CHANGED_NEW_AREA")
	check(history_count() == before, "same-text zone event during settle does not write")
	check(latest().location.zone == "Stormwind City", "stale Stormwind City is not stored as the instance")
	api.zone = "The Stockade"
	api.fire("ZONE_CHANGED_NEW_AREA")
	check(history_count() == before + 1, "changed zone text pays the instance snapshot")
	check(latest().trigger == "instance", "in-instance zone trigger")
	check(latest().location.zone == "The Stockade", "settled instance zone")
	check(latest().location.uiMapId == nil, "instance map id is nil")
	check(latest().location.mapName == nil, "instance map name is nil")
	check(latest().location.x == nil, "instance x is nil")
	check(latest().location.y == nil, "instance y is nil")
	check(latest().location.inInstance == true, "inInstance")
	check(latest().location.instanceType == "party", "instance type")

	load_addon()
	api.inInstance = true
	api.instanceType = "party"
	api.fire("PLAYER_ENTERING_WORLD", false, false)
	check(latest() == nil, "instance PEW waits for the deadline when no zone event arrives")
	api.flush()
	check(latest() ~= nil and latest().trigger == "instance", "deadline pays instance if the zone event never arrives")
end)

H.register("capture", "login_zone_coalesce", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.fire("ZONE_CHANGED_NEW_AREA")
	check(latest() == nil, "same-text zone event during login settle does not write")
	api.flush()
	check(history_count() == 1, "login deadline writes one snapshot")
	check(latest().trigger == "login", "the login snapshot is the one that remains")
	check(latest().location.zone == "Stormwind City", "login deadline uses the current zone")
	api.fire("ZONE_CHANGED_NEW_AREA")
	api.flush()
	check(history_count() == 1, "a later same-zone event does not write again")
	api.zone = "Redridge Mountains"
	api.fire("ZONE_CHANGED_NEW_AREA")
	check(history_count() == 1, "a new zone waits for the short delay")
	api.flush()
	check(history_count() == 2, "a new zone is written after the delay")
	check(latest().trigger == "zone", "later zone trigger")
	check(latest().location.zone == "Redridge Mountains", "later zone text")
end)

H.register("capture", "bank", function()
	load_addon()
	HuckDB = {
		schemaVersion = 1,
		history = {},
		bankCache = {
			name = "Other",
			realm = "Elsewhere",
			items = { { bag = 6, slot = 1, itemId = 1, count = 1 } },
			bagSlotCounts = { purchasedTab1 = { bag = 6, numSlots = 4 } },
			purchasedTabIDs = { 6 },
			cachedAt = "2000-01-01T00:00:00Z",
			cachedServerTime = 1,
		},
	}
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	check(latest().bank.fromCache == false, "other character cache is not attached")
	check(has_item(latest().bank.items, 1) == false, "other character item is absent")

	HuckDB.bankCache = {
		name = "Richard",
		realm = "Everlook",
		items = {
			{
				bag = 6,
				bagName = "purchasedTab1",
				slot = 1,
				itemId = 999,
				count = 2,
				quality = 1,
				link = "item:999",
				bound = true,
				itemLevel = 21,
				requiredSkill = 25,
				classID = 4,
				ready = true,
			},
		},
		bagSlotCounts = { purchasedTab1 = { bag = 6, numSlots = 4 } },
		purchasedTabIDs = { 6 },
		cachedAt = "2001-01-01T00:00:00Z",
		cachedServerTime = 2,
	}
	api.slash()
	check(latest().trigger == "slash", "slash writes immediately")
	check(latest().bank.fromCache == true, "matching cache is attached")
	check(latest().bank.scanned == false, "closed bank does not scan")
	check(latest().bank.items[1].itemId == 999, "cached item id")
	check(latest().bank.items[1].itemLevel == 21, "cached itemLevel is copied")
	check(latest().bank.items[1].requiredSkill == 25, "cached requiredSkill is copied")
	check(latest().bank.items[1].classID == 4, "cached classID is copied")
	check(latest().bank.items[1].ready == true, "cached ready is copied")
	HuckDB.bankCache.items[1].requiredSkill = 1
	check(latest().bank.items[1].requiredSkill == 25, "editing the cache does not change copied requiredSkill")
	check(latest().bank.items ~= HuckDB.bankCache.items, "cached item list is copied")
	check(latest().bank.items[1] ~= HuckDB.bankCache.items[1], "cached item row is copied")
	HuckDB.bankCache.items[1].itemId = 1
	check(latest().bank.items[1].itemId == 999, "editing the cache does not change the snapshot")
	check(api.messages[1] == "Huck snapshot saved. Reloading UI.", "slash prints one line")
	check(api.reloadCount == 1, "slash reloads the UI")

	api.container[6][1].itemID = 1111
	open_bank()
	check(latest().trigger == "slash", "bank open waits before scanning")
	api.flush()
	check(latest().trigger == "bank_open", "bank open trigger")
	check(latest().bank.scanned == true, "open bank scans")
	check(latest().bank.fromCache == false, "live scan is not marked from cache")
	check(latest().bank.openAtScan == true, "open at scan")
	check(latest().bank.items[1].itemId == 1111, "live bank item")
	check(latest().bank.items[1].bag == 6, "live bank bag")
	check(HuckDB.bankCache.name == "Richard", "cache name")
	check(HuckDB.bankCache.realm == "Everlook", "cache realm")
	local opened = latest()
	HuckDB.bankCache.items[1].itemId = 0
	check(opened.bank.items[1].itemId == 1111, "scan snapshot does not share cache rows")

	local before = history_count()
	api.container[6][1].itemID = 2222
	local n = 1
	while n <= 6 do
		api.fire("PLAYERBANKSLOTS_CHANGED")
		n = n + 1
	end
	check(history_count() == before, "bank slot bursts do not write before the throttle")
	api.flush()
	check(history_count() == before + 1, "bank slot burst writes one snapshot")
	check(latest().trigger == "bank_changed", "bank changed trigger")
	check(latest().bank.items[1].itemId == 2222, "throttled scan sees the latest item")
	check(opened.bank.items[1].itemId == 1111, "older bank snapshot keeps its rows")

	local after = history_count()
	close_bank()
	api.container[6][1].itemID = 3333
	n = 1
	while n <= 4 do
		api.fire("PLAYERBANKSLOTS_CHANGED")
		n = n + 1
	end
	api.flush()
	check(history_count() == after, "closed bank ignores slot changes")
	check(latest().bank.items[1].itemId == 2222, "closed slot changes do not replace the scan")
	api.slash()
	check(latest().bank.fromCache == true, "closed slash uses the cache")
	check(latest().bank.items[1].itemId == 2222, "closed slash uses the latest scan")
end)

H.register("capture", "bank_close_flushes_pending", function()
	load_addon()
	api.container[6][1].itemID = 4444
	open_bank()
	api.fire("PLAYERBANKSLOTS_CHANGED")
	close_bank()
	check(latest() ~= nil and latest().trigger == "bank_changed", "close pays a pending bank_changed scan")
	check(latest().bank.scanned == true, "close flush is a live scan")
	check(latest().bank.items[1].itemId == 4444, "close flush sees the moved item")
	local closed = latest()
	api.flush()
	check(latest() == closed, "the delayed bank timer does not write after close")

	load_addon()
	api.container[6][1].itemID = 5555
	open_bank()
	check(latest() == nil, "bank open is still delayed")
	close_bank()
	check(latest() ~= nil and latest().trigger == "bank_open", "close pays a pending bank_open scan")
	check(latest().bank.items[1].itemId == 5555, "early close still scans")

	load_addon()
	open_bank()
	api.flush()
	local idle = history_count()
	close_bank()
	check(history_count() == idle, "idle close writes nothing")

	load_addon()
	api.inCombat = true
	api.fire("PLAYER_REGEN_DISABLED")
	api.container[6][1].itemID = 6666
	open_bank()
	api.fire("PLAYERBANKSLOTS_CHANGED")
	close_bank()
	check(latest() ~= nil and latest().trigger == "bank_changed", "close flush writes in combat")
	check(latest().bank.items[1].itemId == 6666, "combat close flush sees the moved item")

	load_addon()
	api.inCombat = true
	api.fire("PLAYER_REGEN_DISABLED")
	api.container[6][1].itemID = 7777
	open_bank()
	api.flush()
	check(latest() == nil, "bank_open in combat queues instead of writing")
	close_bank()
	check(latest() ~= nil and latest().trigger == "bank_open", "close pays a combat-queued bank scan")
	check(latest().bank.items[1].itemId == 7777, "combat-queued close flush sees the open scan")

	load_addon()
	open_bank()
	close_bank()
	local first = latest()
	api.container[6][1].itemID = 8888
	open_bank()
	check(latest() == first, "reopen does not write immediately")
	api.step()
	check(latest() == first, "a stale open timer does not consume the new delay")
	api.flush()
	check(latest() ~= first and latest().trigger == "bank_open", "the new open still waits then scans")
	check(latest().bank.items[1].itemId == 8888, "reopen scan sees the current bag")
end)

H.register("capture", "bank_complete_multi_container", function()
	load_addon()
	Enum.BagIndex.Characterbanktab = -2
	Enum.BagIndex.CharacterBankTab_2 = 7
	Enum.BagIndex.CharacterBankTab_3 = 8
	api.purchasedTabIDs = { 6, 6, 7 }
	api.numPurchasedTabs = 3
	api.numSlots[6] = 4
	api.numSlots[7] = 4
	api.numSlots[-2] = 0
	api.numSlots[8] = 0
	api.container[6][1].itemID = 1111
	api.container[7] = {
		[1] = {
			itemID = 2222,
			stackCount = 1,
			quality = 1,
			hyperlink = "item:2222",
			isBound = false,
		},
	}
	open_bank()
	api.flush()
	local snap = latest()
	check(snap.trigger == "bank_open", "complete scan uses the bank_open handler")
	check(snap.bank.scanned == true, "complete scan is live")
	check(snap.bank.fromCache == false, "complete scan is not from cache")
	check(snap.bank.openAtScan == true, "complete scan is open")
	check(snap.bank.cachedAt == snap.capturedAt, "live bank uses the snapshot time")
	check(snap.bank.cachedServerTime == snap.serverTime, "live bank uses the snapshot server time")
	check(snap.bank.purchasedTabIDs[1] == 6 and snap.bank.purchasedTabIDs[2] == 6 and snap.bank.purchasedTabIDs[3] == 7, "purchased IDs keep duplicates")
	check(snap.bank.bagSlotCounts.purchasedTab1.bag == 6, "first required bag is tab 6")
	check(snap.bank.bagSlotCounts.purchasedTab2.bag == 7, "second required bag is tab 7")
	check(snap.bank.bagSlotCounts.purchasedTab3 == nil, "duplicate purchased ID is not a third required bag")
	check(snap.bank.bagSlotCounts.CharacterBankTab_1 == nil, "overlapping enum candidate is not counted twice")
	check(snap.bank.bagSlotCounts.Characterbanktab.numSlots == 0, "optional Characterbanktab zero slots is kept")
	check(snap.bank.bagSlotCounts.CharacterBankTab_3.numSlots == 0, "unpurchased CharacterBankTab zero slots is kept")
	check(has_item(snap.bank.items, 1111), "purchased tab item is present")
	check(has_item(snap.bank.items, 2222), "second purchased tab item is present")
	check(#snap.bank.items == 2, "required containers contribute each occupied slot once")
	check(HuckDB.bankCache.cachedServerTime == snap.serverTime, "complete scan replaces the cache time")

	local before = history_count()
	api.container[6][1].itemID = 4444
	api.fire("PLAYERBANKSLOTS_CHANGED")
	api.flush()
	check(history_count() == before + 1, "bank_changed writes after a complete scan")
	check(latest().trigger == "bank_changed", "bank_changed trigger")
	check(latest().bank.scanned == true, "bank_changed scan is live")
	check(has_item(latest().bank.items, 4444), "bank_changed sees the latest required item")
	check(has_item(latest().bank.items, 2222), "bank_changed still includes the other required tab")
	check(latest().bank.cachedServerTime == latest().serverTime, "bank_changed stamps a fresh bank time")

	load_addon()
	HuckDB.bankCache = matching_bank_cache()
	api.container[6] = {}
	open_bank()
	api.flush()
	snap = latest()
	check(snap.bank.scanned == true, "empty purchased tab is a complete scan")
	check(#snap.bank.items == 0, "all-nil slots replace previously non-empty rows")
	check(#HuckDB.bankCache.items == 0, "empty complete scan replaces the cache rows")
	check(HuckDB.bankCache.cachedServerTime == snap.serverTime, "empty complete scan advances the cache time")

	load_addon()
	HuckDB.bankCache = matching_bank_cache()
	api.purchasedTabIDs = {}
	api.numPurchasedTabs = 0
	api.numSlots[6] = 0
	api.container[6] = {}
	open_bank()
	api.flush()
	snap = latest()
	check(snap.bank.scanned == true, "empty purchased list with zero tabs is complete")
	check(#snap.bank.purchasedTabIDs == 0, "zero-purchase scan stores an empty ID list")
	check(#snap.bank.items == 0, "zero-purchase scan has no required rows")
	check(#HuckDB.bankCache.items == 0, "zero-purchase scan replaces the old cache")
	check(HuckDB.bankCache.cachedServerTime == snap.serverTime, "zero-purchase scan advances the cache time")
end)

H.register("capture", "bank_partial_read_keeps_cache", function()
	local function seed_and_open(cache)
		load_addon()
		api.install_auctionator()
		HuckDB.bankCache = cache
		second_bank_tab()
		api.container[6][1].itemID = 1111
		open_bank()
	end

	local function check_fallback(cache, message)
		api.flush()
		local snap = latest()
		check(snap ~= nil, message .. ": snapshot still saves")
		assert_copied_cache(snap, cache, message)
		check(type(snap.wealth) == "table" and snap.wealth.bank.fromCache == true, message .. ": wealth uses the cached bank")
		if HuckAdvice ~= nil and type(snap.advice) == "table" and type(snap.advice.items) == "table" then
			local i = 1
			local sawLive = false
			while i <= #snap.advice.items do
				if snap.advice.items[i].itemId == 1111 and snap.advice.items[i].location == "bank" then
					sawLive = true
				end
				i = i + 1
			end
			check(sawLive == false, message .. ": advice does not use partial live bank rows")
		end
	end

	local cache = matching_bank_cache({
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
		},
	})

	seed_and_open(cache)
	C_Bank.FetchPurchasedBankTabIDs = nil
	check_fallback(cache, "missing purchased IDs")

	seed_and_open(cache)
	api.purchasedTabIDsThrow = true
	check_fallback(cache, "thrown purchased IDs")

	seed_and_open(cache)
	api.purchasedTabIDs = { 6, "bad" }
	check_fallback(cache, "malformed purchased IDs")

	seed_and_open(cache)
	api.deniedTables[api.purchasedTabIDs] = true
	check_fallback(cache, "inaccessible purchased IDs")

	seed_and_open(cache)
	api.purchasedTabIDs = {}
	api.numPurchasedTabs = 1
	check_fallback(cache, "empty IDs without a zero purchase count")

	seed_and_open(cache)
	api.numSlots[7] = 0
	check_fallback(cache, "zero capacity on a required tab")

	seed_and_open(cache)
	api.numSlots[7] = 1.5
	check_fallback(cache, "invalid fractional slot count")

	seed_and_open(cache)
	api.numSlots[7] = -1
	check_fallback(cache, "invalid negative slot count")

	seed_and_open(cache)
	C_Container.GetContainerItemInfo = nil
	check_fallback(cache, "missing slot API")

	seed_and_open(cache)
	api.containerItemInfoThrow[7] = { [1] = true }
	check_fallback(cache, "thrown slot read")

	seed_and_open(cache)
	api.deniedTables[api.container[7][1]] = true
	check_fallback(cache, "inaccessible slot result")

	seed_and_open(cache)
	api.container[7][1] = { stackCount = 1 }
	check_fallback(cache, "unexpected slot shape")

	local legacy = matching_bank_cache({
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
		},
	})
	legacy.cachedAt = nil
	legacy.cachedServerTime = nil
	seed_and_open(legacy)
	api.numSlots[7] = 0
	api.flush()
	local snap = latest()
	check(snap.bank.fromCache == true, "legacy cache without timestamps is still copied")
	check(snap.bank.cachedAt == nil, "legacy fallback keeps a missing cachedAt")
	check(snap.bank.cachedServerTime == nil, "legacy fallback keeps a missing cachedServerTime")
	check(has_item(snap.bank.items, 6948), "legacy fallback keeps the cached rows")
	check(has_item(snap.bank.items, 1111) == false, "legacy fallback omits partial live rows")
	check(HuckDB.bankCache.cachedServerTime == nil, "legacy saved cache stays without a timestamp")
end)

H.register("capture", "bank_partial_read_without_matching_cache", function()
	load_addon()
	second_bank_tab()
	api.container[6][1].itemID = 1111
	api.numSlots[7] = 0
	open_bank()
	api.flush()
	local snap = latest()
	check(snap ~= nil, "failed scan with no cache still saves")
	check(snap.bank.scanned == false, "no cache: scanned is false")
	check(snap.bank.fromCache == false, "no cache: fromCache is false")
	check(snap.bank.openAtScan == false, "no cache: openAtScan is false")
	check(#snap.bank.items == 0, "no cache: no partial rows")
	check(count_keys(snap.bank.bagSlotCounts) == 0, "no cache: no partial counts")
	check(snap.bank.cachedAt == nil, "no cache: no bank timestamp")
	check(snap.bank.cachedServerTime == nil, "no cache: no bank server time")
	check(snap.bank.purchasedTabIDs == nil, "no cache: no purchased IDs")
	check(HuckDB.bankCache == nil, "no cache remains unset")

	load_addon()
	local other = matching_bank_cache({ name = "Other", realm = "Elsewhere" })
	HuckDB.bankCache = other
	second_bank_tab()
	api.container[6][1].itemID = 1111
	api.numSlots[7] = 0
	open_bank()
	api.flush()
	snap = latest()
	check(snap.bank.fromCache == false, "other character cache is not attached")
	check(#snap.bank.items == 0, "other character cache does not leak rows")
	check(snap.bank.cachedServerTime == nil, "other character cache does not lend a timestamp")
	check(HuckDB.bankCache.name == "Other", "unrelated cache is preserved")
	check(HuckDB.bankCache.items[1].itemId == 999, "unrelated cache rows are preserved")

	api.numSlots[7] = 4
	api.container[7] = {
		[1] = {
			itemID = 2222,
			stackCount = 1,
			quality = 1,
			hyperlink = "item:2222",
			isBound = false,
		},
	}
	api.fire("PLAYERBANKSLOTS_CHANGED")
	api.flush()
	snap = latest()
	check(snap.bank.scanned == true, "restored reads make the next scan complete")
	check(has_item(snap.bank.items, 1111), "restored scan includes the first required tab")
	check(has_item(snap.bank.items, 2222), "restored scan includes the second required tab")
	check(HuckDB.bankCache.name == "Richard", "complete scan replaces the other character cache")
	check(HuckDB.bankCache.cachedServerTime == snap.serverTime, "complete scan writes a fresh cache time")
end)

H.register("capture", "bank_close_flush_fallback", function()
	load_addon()
	local cache = matching_bank_cache({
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
		},
	})
	HuckDB.bankCache = cache
	second_bank_tab()
	api.container[6][1].itemID = 1111
	open_bank()
	api.fire("PLAYERBANKSLOTS_CHANGED")
	api.numSlots[7] = 0
	close_bank()
	local snap = latest()
	check(snap ~= nil and snap.trigger == "bank_changed", "failed close flush still writes the pending trigger")
	assert_copied_cache(snap, cache, "failed close flush")
	local closed = snap
	api.flush()
	check(latest() == closed, "stale bank timer does not write after a failed close flush")

	load_addon()
	HuckDB.bankCache = cache
	api.container[6][1].itemID = 5555
	open_bank()
	api.fire("PLAYERBANKSLOTS_CHANGED")
	api.canViewBank = false
	api.fire("BANKFRAME_CLOSED")
	snap = latest()
	check(snap ~= nil and snap.trigger == "bank_changed", "false viewability still pays the pending close flush")
	check(snap.bank.scanned == false, "explicit false CanViewBank vetoes the live close scan")
	check(snap.bank.fromCache == true, "viewability veto falls back to the matching cache")
	check(snap.bank.openAtScan == false, "viewability veto is not an open live scan")
	check(has_item(snap.bank.items, 6948), "viewability veto keeps cached rows")
	check(has_item(snap.bank.items, 5555) == false, "viewability veto does not keep close-time bag rows")
	closed = snap
	api.flush()
	check(latest() == closed, "stale bank timer does not write after a viewability veto")
end)

H.register("capture", "overview_bank_age", function()
	load_addon()
	local oldTime = api.serverTime - 3600
	HuckDB.bankCache = matching_bank_cache({
		cachedAt = "2001-01-01T00:00:00Z",
		cachedServerTime = oldTime,
	})
	api.slash()
	api.slash("show")
	local model = HuckOverview.lastModel
	check(model.bankFromCache == true, "cached bank marks the overview fromCache")
	check(model.bankAge == 3600, "overview bank age uses the cache timestamp")
	check(HuckOverview.views.ageBank.label:GetText() == "Bank 1h cached", "cached bank chip shows the bank's own age")
	check(HuckOverview.views.bankAge:GetText() == "cached 1h", "cached bank column uses the bank age")

	load_addon()
	open_bank()
	api.flush()
	api.slash("show")
	model = HuckOverview.lastModel
	local snap = latest()
	check(snap.bank.scanned == true, "live bank scan is present for the age chip")
	check(model.bankFromCache ~= true, "live bank is not cached")
	check(model.bankAge == 0, "live bank age uses the live bank timestamp")
	check(HuckOverview.views.ageBank.label:GetText() == "Bank live", "live bank chip shows live")
	check(HuckOverview.views.bankAge:GetText() == "live", "live bank column shows live")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	snap = latest()
	check(type(snap.serverTime) == "number", "snapshot still has a time")
	check(snap.bank.cachedServerTime == nil, "login without a bank scan has no bank timestamp")
	api.slash("show")
	model = HuckOverview.lastModel
	check(model.bankAge == nil, "missing bank timestamp does not borrow the snapshot time")
	check(HuckOverview.views.ageBank.label:GetText() == "Bank not yet scanned", "missing bank chip is never scanned")
	check(HuckOverview.views.bankAge:GetText() == "not yet scanned", "missing bank column is never scanned")
end)

H.register("capture", "combat_and_logout", function()
	load_addon()
	api.inCombat = true
	api.fire("PLAYER_REGEN_DISABLED")
	api.slash()
	check(latest() == nil, "slash in combat does not write")
	check(#api.messages == 0, "queued slash does not print yet")
	check(api.reloadCount == 0, "queued slash does not reload yet")
	api.inInstance = true
	api.instanceType = "party"
	api.zone = "The Stockade"
	api.fire("ZONE_CHANGED_NEW_AREA")
	api.flush()
	check(latest() == nil, "zone in combat does not write")
	api.inCombat = false
	api.fire("PLAYER_REGEN_ENABLED")
	check(latest() ~= nil and latest().trigger == "instance", "leaving combat flushes the last trigger")
	check(#api.messages == 0, "a flushed zone does not print the slash line")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local loginSnap = latest()
	api.inCombat = true
	api.fire("PLAYER_REGEN_DISABLED")
	api.slash()
	api.fire("PLAYER_LOGOUT")
	check(latest().trigger == "logout", "logout writes in combat before any timer flush")
	check(latest() ~= loginSnap, "logout is a new snapshot")
	local logoutSnap = latest()
	api.flush()
	check(latest() == logoutSnap, "flush after logout does not replace the logout snapshot")
	check(latest().trigger == "logout", "trigger stays logout")
end)

H.register("capture", "combat_api", function()
	load_addon()
	api.inCombat = true
	api.slash()
	check(latest() == nil, "UnitAffectingCombat blocks slash without the regen event")
	api.inCombat = false
	api.slash()
	check(latest() ~= nil and latest().trigger == "slash", "slash writes when combat is over")
	check(api.messages[1] == "Huck snapshot saved. Reloading UI.", "slash line after combat")
	check(api.reloadCount == 1, "slash after combat reloads the UI")
end)

H.register("capture", "history_cap", function()
	load_addon()
	local i = 1
	while i <= 10 do
		api.xp = i
		api.slash()
		i = i + 1
	end
	check(history_count() == 8, "history keeps 8 snapshots")
	check(latest().character.xp == 10, "latest is the last snapshot")
	check(HuckDB.history[1].character.xp == 3, "history drops the oldest")
	check(HuckDB.history[8] == latest(), "latest is history entry 8")
end)

H.register("capture", "reload_flush", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	check(latest() == nil, "reload setup login is delayed")
	api.fire("PLAYER_LOGOUT")
	check(latest().trigger == "logout", "logout writes before the login timer flushes")
	local logoutSnap = latest()
	api.flush()
	check(latest() == logoutSnap, "the login timer does not run after logout")
	ReloadUI()
	api.fire("PLAYER_LOGOUT")
	check(latest().trigger == "reload", "ReloadUI plus logout labels the flushed snapshot reload")
	local reloadSnap = latest()
	api.fire("PLAYER_ENTERING_WORLD", false, true)
	check(latest() == reloadSnap, "reload entry does not write synchronously")
	api.flush()
	check(latest().trigger == "reload", "reload settle is the next in-memory snapshot")
end)

H.register("capture", "timer_missing", function()
	load_addon()
	C_Timer = nil
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	check(latest() ~= nil and latest().trigger == "login", "missing C_Timer writes login immediately")
end)

H.register("capture", "reenter", function()
	load_addon()
	api.xp = 1
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.on_money = function()
		api.on_money = nil
		api.xp = 77
		api.slash()
	end
	api.flush()
	check(history_count() == 2, "a snapshot requested during a build is not dropped")
	check(HuckDB.history[1].trigger == "login", "the in-progress snapshot still commits")
	check(HuckDB.history[1].character.xp == 1, "the first snapshot keeps the xp it read")
	check(latest().trigger == "slash", "the later trigger wins")
	check(latest().character.xp == 77, "the later snapshot reads the new xp")
end)

H.register("capture", "commit_error", function()
	load_addon()
	api.slash()
	local before = latest()
	check(type(before) == "table", "baseline snapshot for the error case")
	check(api.reloadCount == 1, "successful slash reloads")
	local history = {}
	setmetatable(history, {
		__newindex = function()
			error("disk full")
		end,
	})
	HuckDB.history = history
	api.slash()
	check(latest() == before, "a failed commit keeps the previous latest")
	check(type(HuckDB.lastError) == "string", "a failed commit sets lastError")
	check(api.reloadCount == 1, "a failed slash does not reload")
	HuckDB.history = { before }
	api.slash()
	check(latest() ~= before, "the next slash commits again")
	check(HuckDB.lastError == nil, "a successful snapshot clears lastError")
	check(api.reloadCount == 2, "the recovered slash reloads")
end)

H.register("capture", "map_xy", function()
	load_addon()
	local pos = {}
	function pos:GetXY()
		return 0.25, 0.75
	end
	local original = C_Map.GetPlayerMapPosition
	C_Map.GetPlayerMapPosition = function(_, unit)
		if unit ~= "player" then
			error("unit is not player: " .. tostring(unit))
		end
		return pos
	end
	local ok, err = pcall(api.slash)
	C_Map.GetPlayerMapPosition = original
	if not ok then
		error(err)
	end
	check(latest().location.x == 0.25, "map position x comes from GetXY")
	check(latest().location.y == 0.75, "map position y comes from GetXY")
end)

H.register("capture", "distinct_class_talents", function()
	load_addon()
	api.activeConfigID = 5000
	api.slash()
	local snap = latest()
	check(type(snap) == "table", "class talent snapshot")
	if type(snap) ~= "table" then
		return
	end
	check(snap.talents.combat.importString == api.importString, "combat import string")
	check(snap.talents.classTalents ~= nil, "class talents present when the config differs")
	check(snap.talents.classTalents.importString == api.activeImport, "class talent import string")
	check(snap.talents.classTalents.configId == 5000, "class talent config id")
end)

H.register("capture", "logout_session_cache", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local loginSnap = latest()
	check(loginSnap.character.fromCache == false, "login character is live")
	check(loginSnap.bags.fromCache == false, "login bags are live")
	check(loginSnap.talents.fromCache == false, "login talents are live")
	check(loginSnap.cachedSections == nil, "login does not list cached list sections")
	api.degrade_logout()
	api.fire("PLAYER_LOGOUT")
	local snap = latest()
	check(snap ~= loginSnap, "logout still writes a snapshot")
	check(snap.trigger == "logout", "logout trigger after a live capture")
	check(snap.character.fromCache == true, "logout zeros overlay last-good character reads")
	check(snap.character.money == 12345, "logout money keeps the last-good value")
	check(snap.character.xp == 100, "logout xp keeps the last-good value")
	check(snap.character.xpMax == 20000, "logout xpMax keeps the last-good value")
	check(snap.bags.fromCache == false, "confirmed empty bags stay live")
	check(snap.bags.enumerated == true, "empty bags were enumerated")
	check(#snap.bags.items == 0, "confirmed empty bags do not restore cached items")
	check(snap.talents.fromCache == true, "logout talents come from the session cache")
	check(snap.talents.combat.importString == api.importString, "logout talents keep the cached import string")
	check(#snap.talents.combat.nodes == 1, "logout talents keep cached nodes")
	local head = find_equip(snap.equipment, 1)
	check(head ~= nil and head.itemId == 11111, "logout equipment keeps the cached head")
	check(head.itemLevel == 20, "logout equipment keeps itemLevel")
	check(head.requiredSkill == 1, "logout equipment keeps requiredSkill")
	check(head.classID == 4, "logout equipment keeps classID")
	check(head.ready == true, "logout equipment keeps ready")
	check(cached_section(snap, "equipment") ~= nil and cached_section(snap, "equipment").fromCache == true, "equipment is listed in cachedSections")
	check(cached_section(snap, "skills") ~= nil, "skills are listed in cachedSections")
	check(cached_section(snap, "quests") ~= nil, "quests are listed in cachedSections")
	check(#snap.skills == 1 and snap.skills[1].name == "Lockpicking", "logout skills keep the cached skill")
	check(#snap.quests == 1 and snap.quests[1].level == 2, "logout quests keep the cached level")
	check(snap.quests[1].isComplete == true, "logout quests keep isComplete")
	check(snap.quests[1].objectives[1].text == "Pick a pocket", "logout quests keep objectives")
	check(snap.completedQuests.fromCache == true, "logout completed quests come from the session cache")
	check(#snap.completedQuests.ids == 3, "logout completed quests keep cached ids")
	check(snap.location.zone == "Stormwind City", "logout location stays live")
	check(rep_named(snap.reputations, "Stormwind") ~= nil, "logout reputations stay live")
	check(rep_named(snap.reputations, "Ironforge") ~= nil, "logout reputations still expand collapsed groups")
	snap.character.money = 1
	api.fire("PLAYER_LOGOUT")
	check(latest() ~= snap, "a second logout writes again")
	check(latest().character.money == 12345, "a second logout still keeps last-good money")
	check(#latest().bags.items == 0, "live empty bags are copied")
	check(snap.character.money == 1, "the earlier logout snapshot keeps the edit")
end)

H.register("capture", "logout_cache_from_entering", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	check(latest() == nil, "PEW still does not write")
	api.degrade_logout()
	api.fire("PLAYER_LOGOUT")
	local snap = latest()
	check(snap ~= nil and snap.trigger == "logout", "logout during settle uses the PEW cache")
	check(snap.character.fromCache == true, "logout zeros during settle overlay last-good reads")
	check(snap.character.money == 12345, "logout during settle keeps last-good money")
	check(#snap.bags.items == 0, "confirmed empty bags are not replaced from PEW cache")
end)

H.register("capture", "logout_skips_empty_session", function()
	load_addon()
	api.degrade_logout()
	api.fire("PLAYER_LOGOUT")
	check(latest() == nil, "logout without a live capture does not write an empty snapshot")

	local previous = {
		schemaVersion = 1,
		addon = "Huck",
		addonVersion = "1.0.0",
		trigger = "login",
		capturedAt = "2000-01-01T00:00:00Z",
		client = { isCamelot = true },
		character = { name = "Richard", realm = "Everlook", money = 832, xpMax = 20000 },
		location = { zone = "Stormwind City" },
		equipment = { { slot = 1, itemId = 11111 } },
		bags = { items = {}, bagSlotCounts = {} },
		bank = { scanned = false, fromCache = false, openAtScan = false, items = {}, bagSlotCounts = {} },
		skills = {},
		quests = {},
		talents = {},
		reputations = {},
	}
	load_addon()
	HuckDB = {
		schemaVersion = 1,
		latest = previous,
		history = { previous },
	}
	api.degrade_logout()
	api.fire("PLAYER_LOGOUT")
	check(latest() == previous, "empty logout does not clobber the previous snapshot")
	check(latest().character.money == 832, "previous money remains")
	check(history_count() == 1, "empty logout does not append history")
end)

H.register("capture", "logout_partial_cache", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.container = {}
	api.skills = {}
	api.fire("PLAYER_LOGOUT")
	local snap = latest()
	check(snap.trigger == "logout", "partial logout still writes")
	check(snap.character.fromCache == false, "live character is not marked fromCache")
	check(snap.character.money == 12345, "live money is kept")
	check(snap.bags.fromCache == false, "empty bags that enumerated are not cached")
	check(#snap.bags.items == 0, "confirmed empty bags stay empty")
	check(cached_section(snap, "skills") ~= nil, "empty skills use the cache")
	check(cached_section(snap, "equipment") == nil, "live equipment is not listed in cachedSections")
	check(find_equip(snap.equipment, 1).itemId == 11111, "live equipment is kept")
end)

H.register("capture", "logout_cache_character_mismatch", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.degrade_logout()
	api.name = "Other"
	api.fire("PLAYER_LOGOUT")
	check(latest().trigger == "login", "mismatched logout does not replace the live snapshot")
	check(latest().character.name == "Richard", "previous character remains")
end)

H.register("capture", "reload_does_not_use_session_cache", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.degrade_logout()
	ReloadUI()
	api.fire("PLAYER_LOGOUT")
	local snap = latest()
	check(snap.trigger == "reload", "ReloadUI plus logout stays reload")
	check(snap.character.fromCache == false, "reload does not attach the session cache")
	check(snap.character.money == 0, "reload writes the live money even when zero")
	check(#snap.skills == 0, "reload writes live empty skills")
	check(snap.cachedSections == nil, "reload does not list cached list sections")
end)

H.register("capture", "recipes", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	check(#latest().recipes.items == 0, "recipes start empty")

	HuckDB.recipeCache = {
		name = "Other",
		realm = "Elsewhere",
		items = { { recipeId = 1, spellId = 1, name = "Wrong", profession = "Enchanting" } },
		cachedAt = "2000-01-01T00:00:00Z",
		cachedServerTime = 1,
	}
	api.slash()
	check(recipe_named(latest().recipes.items, "Wrong") == nil, "other character recipe cache is not attached")

	HuckDB.recipeCache = {
		name = "Richard",
		realm = "Everlook",
		items = {
			{ recipeId = 7418, spellId = 7418, name = "Enchant Bracer - Minor Health", profession = "Enchanting", professionId = 333 },
		},
		cachedAt = "2001-01-01T00:00:00Z",
		cachedServerTime = 2,
	}
	api.slash()
	check(latest().recipes.fromCache == true, "matching recipe cache is attached")
	check(latest().recipes.scanned == false, "closed trade skill uses the cache")
	check(latest().recipes.items[1].recipeId == 7418, "cached recipe id")
	check(latest().recipes.items ~= HuckDB.recipeCache.items, "cached recipe list is copied")
	HuckDB.recipeCache.items[1].recipeId = 1
	check(latest().recipes.items[1].recipeId == 7418, "editing the recipe cache does not change the snapshot")

	api.tradeSkillReady = true
	api.fire("TRADE_SKILL_SHOW")
	check(latest().trigger ~= "trade_skill", "trade skill show waits before scanning")
	api.flush()
	check(latest().trigger == "trade_skill", "trade skill trigger")
	check(latest().recipes.scanned == true, "open trade skill scans")
	check(latest().recipes.fromCache == false, "live recipe scan is not marked from cache")
	check(latest().recipes.openAtScan == true, "open at scan")
	check(recipe_named(latest().recipes.items, "Enchant Bracer - Minor Health") ~= nil, "learned enchanting recipe")
	check(recipe_named(latest().recipes.items, "Runed Copper Rod") ~= nil, "second learned recipe")
	check(recipe_named(latest().recipes.items, "Not Learned") == nil, "unlearned recipes are skipped")
	check(latest().recipes.items[1].profession == "Enchanting", "recipe profession")
	check(latest().recipes.items[1].professionId == 333, "recipe profession id")
	check(HuckDB.recipeCache.name == "Richard", "recipe cache name")
	check(#HuckDB.recipeCache.items == 2, "recipe cache stores learned recipes")

	api.profession = { professionName = "Poisons", professionID = 40, isPrimaryProfession = false }
	api.recipes = {
		{ recipeID = 3420, name = "Crippling Poison", learned = true },
		{ recipeID = 5763, name = "Mind-numbing Poison", learned = true },
	}
	api.fire("TRADE_SKILL_CLOSE")
	api.fire("TRADE_SKILL_SHOW")
	api.flush()
	check(recipe_named(latest().recipes.items, "Crippling Poison") ~= nil, "poison recipe from the later scan")
	check(recipe_named(latest().recipes.items, "Enchant Bracer - Minor Health") ~= nil, "enchanting recipes stay after a later profession scan")
	check(#latest().recipes.items == 4, "profession scans merge")

	api.fire("TRADE_SKILL_CLOSE")
	api.tradeSkillReady = false
	api.slash()
	check(latest().recipes.fromCache == true, "closed slash uses the recipe cache")
	check(recipe_named(latest().recipes.items, "Crippling Poison") ~= nil, "closed slash keeps poisons")
	check(recipe_named(latest().recipes.items, "Runed Copper Rod") ~= nil, "closed slash keeps enchanting")
end)

H.register("capture", "recipes_session_cache", function()
	load_addon()
	api.tradeSkillReady = true
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	check(recipe_named(latest().recipes.items, "Runed Copper Rod") ~= nil, "login with the window open scans recipes")
	api.tradeSkillReady = false
	api.recipes = {}
	HuckDB.recipeCache = nil
	api.fire("PLAYER_LOGOUT")
	local snap = latest()
	check(snap.recipes.fromCache == true, "logout recipes come from the session cache")
	check(recipe_named(snap.recipes.items, "Enchant Bracer - Minor Health") ~= nil, "logout keeps cached recipes")
end)

H.register("capture", "recipes_missing_api", function()
	load_addon()
	C_TradeSkillUI = nil
	GetNumTradeSkills = nil
	api.slash()
	local snap = latest()
	check(type(snap) == "table", "missing trade skill APIs still write a snapshot")
	check(type(snap.recipes) == "table", "recipes section remains")
	check(#snap.recipes.items == 0, "missing trade skill APIs leave recipes empty")
end)

H.register("capture", "recipes_classic_fallback", function()
	load_addon()
	C_TradeSkillUI = nil
	api.classicTradeSkills = {
		{ name = "Materials", skillType = "header" },
		{ name = "Crippling Poison", skillType = "optimal", link = "|Henchant:3420|h[Crippling Poison]|h" },
	}
	api.profession = { professionName = "Poisons", professionID = 40 }
	api.slash()
	local snap = latest()
	check(#snap.recipes.items == 1, "classic trade skill headers are skipped")
	check(snap.recipes.items[1].name == "Crippling Poison", "classic recipe name")
	check(snap.recipes.items[1].spellId == 3420, "classic recipe spell id from the link")
	check(snap.recipes.items[1].profession == "Poisons", "classic recipe profession")
end)

H.register("capture", "recipes_npc_skipped", function()
	load_addon()
	api.tradeSkillReady = true
	api.npcCrafting = true
	api.slash()
	check(#latest().recipes.items == 0, "NPC crafting is not stored as player recipes")
end)

H.register("capture", "trade_skill_close_flushes", function()
	load_addon()
	HuckDB.recipeCache = {
		name = "Richard",
		realm = "Everlook",
		items = {
			{ recipeId = 7418, spellId = 7418, name = "Enchant Bracer - Minor Health", profession = "Enchanting" },
		},
		cachedAt = "2001-01-01T00:00:00Z",
		cachedServerTime = 2,
	}
	api.tradeSkillReady = true
	api.fire("TRADE_SKILL_SHOW")
	api.tradeSkillReady = false
	api.recipes = {}
	api.fire("TRADE_SKILL_CLOSE")
	check(latest() == nil or latest().trigger ~= "trade_skill", "not-ready close does not flush a mid-switch scan")
	api.slash()
	check(recipe_named(latest().recipes.items, "Enchant Bracer - Minor Health") ~= nil, "not-ready close keeps the existing recipe cache")
end)

H.register("capture", "recipes_unnamed_scan_keeps_cache", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	HuckDB.recipeCache = {
		name = "Richard",
		realm = "Everlook",
		items = {
			{
				recipeId = 7418,
				spellId = 7418,
				name = "Enchant Bracer - Minor Health",
				profession = "Enchanting",
				professionId = 333,
			},
		},
		cachedAt = "2001-01-01T00:00:00Z",
		cachedServerTime = 2,
	}
	api.tradeSkillReady = true
	api.profession = { professionID = 40 }
	api.tradeSkillLine = nil
	api.recipes = {
		{ recipeID = 3420, name = "Crippling Poison", learned = true },
	}
	api.slash()
	local snap = latest()
	check(recipe_named(snap.recipes.items, "Enchant Bracer - Minor Health") ~= nil, "unnamed scan keeps cached enchanting")
	check(recipe_named(snap.recipes.items, "Crippling Poison") ~= nil, "unnamed scan still stores the live recipe")
	check(#snap.recipes.items == 2, "unnamed scan merges instead of replacing")
end)

H.register("capture", "recipes_name_falls_back_to_trade_skill_line", function()
	load_addon()
	api.tradeSkillReady = true
	api.profession = { professionID = 333 }
	api.tradeSkillLine = "Enchanting"
	api.slash()
	local row = recipe_named(latest().recipes.items, "Runed Copper Rod")
	check(row ~= nil, "scan still finds recipes")
	check(row.profession == "Enchanting", "GetTradeSkillLine fills a missing professionName")
	check(row.professionId == 333, "profession id is kept from GetBaseProfessionInfo")
end)

H.register("capture", "recipes_empty_scan_keeps_cache", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	HuckDB.recipeCache = {
		name = "Richard",
		realm = "Everlook",
		items = {
			{
				recipeId = 7418,
				spellId = 7418,
				name = "Enchant Bracer - Minor Health",
				profession = "Enchanting",
			},
			{
				recipeId = 3420,
				spellId = 3420,
				name = "Crippling Poison",
				profession = "Poisons",
			},
		},
		cachedAt = "2001-01-01T00:00:00Z",
		cachedServerTime = 2,
	}
	api.tradeSkillReady = true
	api.profession = { professionName = "Enchanting", professionID = 333 }
	api.recipes = {}
	api.slash()
	check(latest().recipes.fromCache == true, "empty live scan keeps the cache")
	check(recipe_named(latest().recipes.items, "Enchant Bracer - Minor Health") ~= nil, "empty scan does not drop enchanting")
	check(recipe_named(latest().recipes.items, "Crippling Poison") ~= nil, "empty scan does not drop poisons")
end)

H.register("capture", "recipes_empty_scan_does_not_copy_other_character_time", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	HuckDB.recipeCache = {
		name = "Other",
		realm = "Elsewhere",
		items = {
			{
				recipeId = 7418,
				spellId = 7418,
				name = "Enchant Bracer - Minor Health",
				profession = "Enchanting",
			},
		},
		cachedAt = "2000-01-01T00:00:00Z",
		cachedServerTime = 1,
	}
	api.tradeSkillReady = true
	api.profession = { professionName = "Fishing", professionID = 356 }
	api.recipes = {}
	api.slash()
	check(recipe_named(latest().recipes.items, "Enchant Bracer - Minor Health") == nil, "other character recipes are not attached")
	check(HuckDB.recipeCache.name == "Richard", "empty scan writes this character cache")
	check(HuckDB.recipeCache.cachedAt ~= "2000-01-01T00:00:00Z", "empty scan does not keep another character timestamp")
	check(HuckDB.recipeCache.cachedServerTime ~= 1, "empty scan does not keep another character server time")
	check(latest().recipes.cachedAt ~= "2000-01-01T00:00:00Z", "snapshot does not publish another character timestamp")
	api.tradeSkillReady = false
	api.slash()
	check(latest().recipes.cachedAt ~= "2000-01-01T00:00:00Z", "later cache attach does not publish another character timestamp")
end)

H.register("capture", "recipes_unnamed_scan_keeps_named_profession", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	HuckDB.recipeCache = {
		name = "Richard",
		realm = "Everlook",
		items = {
			{
				recipeId = 7418,
				spellId = 7418,
				name = "Enchant Bracer - Minor Health",
				profession = "Enchanting",
				professionId = 333,
			},
			{
				recipeId = 7421,
				spellId = 7421,
				name = "Runed Copper Rod",
				profession = "Enchanting",
				professionId = 333,
			},
		},
		cachedAt = "2001-01-01T00:00:00Z",
		cachedServerTime = 2,
	}
	api.tradeSkillReady = true
	api.profession = { professionID = 333 }
	api.tradeSkillLine = nil
	api.recipes = {
		{ recipeID = 7418, name = "Enchant Bracer - Minor Health", learned = true },
	}
	api.slash()
	local snap = latest()
	check(#snap.recipes.items == 2, "unnamed scan does not drop the rest of the profession")
	check(recipe_named(snap.recipes.items, "Enchant Bracer - Minor Health").profession == "Enchanting", "unnamed scan keeps the cached profession name")
	check(recipe_named(snap.recipes.items, "Runed Copper Rod") ~= nil, "unnamed scan keeps named recipes missing from the live list")
end)

H.register("capture", "recipes_named_scan_replaces_unnamed", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.tradeSkillReady = true
	api.profession = { professionID = 333 }
	api.tradeSkillLine = nil
	api.slash()
	check(recipe_named(latest().recipes.items, "Runed Copper Rod") ~= nil, "unnamed scan stores the recipe")
	check(recipe_named(latest().recipes.items, "Runed Copper Rod").profession == nil, "unnamed scan has no profession name")
	check(recipe_named(latest().recipes.items, "Runed Copper Rod").professionId == 333, "unnamed scan still stores profession id")
	local unnamedCount = #latest().recipes.items
	api.profession = { professionName = "Enchanting", professionID = 333 }
	api.slash()
	local snap = latest()
	check(#snap.recipes.items == unnamedCount, "named scan does not duplicate unnamed rows")
	check(recipe_named(snap.recipes.items, "Runed Copper Rod").profession == "Enchanting", "named scan fills the profession")
	check(recipe_named(snap.recipes.items, "Not Learned") == nil, "unlearned recipes stay skipped")
end)

H.register("capture", "talents_missing_names", function()
	load_addon()
	C_Spell = nil
	C_SpecializationInfo.GetSpecialization = nil
	C_SpecializationInfo.GetSpecializationInfo = nil
	api.slash()
	local snap = latest()
	check(type(snap.talents.combat.nodes[1].spellId) == "number", "missing name APIs keep spell id")
	check(snap.talents.combat.nodes[1].name == nil, "missing spell name is omitted")
	check(snap.talents.combat.loadoutName == "Combat", "loadout name still comes from config info")
	check(snap.talents.combat.spec == "Combat", "spec falls back to the group with spent points")
	check(snap.talents.combat.breakdown[1].spellId == 1752, "breakdown still has spell id")
	check(snap.talents.combat.importString == api.importString, "import string is kept")
end)

H.register("capture", "talents_override_name", function()
	load_addon()
	api.overrideName = "Improved Sinister Strike"
	api.slash()
	check(latest().talents.combat.nodes[1].name == "Improved Sinister Strike", "definition overrideName wins")
	check(latest().talents.combat.breakdown[1].name == "Improved Sinister Strike", "breakdown uses overrideName")
end)

H.register("capture", "reputations_missing_expand", function()
	load_addon()
	C_Reputation.ExpandAllFactionHeaders = nil
	C_Reputation.ExpandFactionHeader = nil
	C_Reputation.CollapseFactionHeader = nil
	api.slash()
	local snap = latest()
	check(rep_named(snap.reputations, "Stormwind") ~= nil, "visible factions remain without expand")
	check(rep_named(snap.reputations, "Ironforge") == nil, "collapsed children stay hidden without expand")
	check(rep_named(snap.reputations, "Alliance") ~= nil, "the collapsed header itself is still listed")
end)

H.register("capture", "reputations_missing_label", function()
	load_addon()
	FACTION_STANDING_LABEL5 = nil
	FACTION_STANDING_LABEL4 = nil
	api.slash()
	check(rep_named(latest().reputations, "Stormwind").standingLabel == nil, "missing standing labels are omitted")
	check(rep_named(latest().reputations, "Stormwind").standing == 3000, "numeric standing remains")
end)

H.register("capture", "completed_quests_missing_api", function()
	load_addon()
	C_QuestLog.GetAllCompletedQuestIDs = nil
	api.slash()
	check(latest().completedQuests == nil, "missing completed quest API omits the section")
end)

H.register("capture", "completed_quests_hash_fallback", function()
	load_addon()
	C_QuestLog.GetAllCompletedQuestIDs = nil
	function GetQuestsCompleted()
		return { [9] = true, [4] = true, [12] = true }
	end
	api.slash()
	local ids = latest().completedQuests.ids
	check(#ids == 3, "GetQuestsCompleted hash is collected")
	check(ids[1] == 4 and ids[2] == 9 and ids[3] == 12, "hash ids are sorted")
end)

H.register("capture", "completed_quests_cap", function()
	load_addon()
	local ids = {}
	local i = 1
	while i <= 4001 do
		ids[i] = i
		i = i + 1
	end
	api.completedQuestIDs = ids
	api.slash()
	check(#latest().completedQuests.ids == 4000, "completed quest ids are capped")
	check(latest().completedQuests.count == 4001, "completed quest count is the uncapped total")
	check(latest().completedQuests.truncated == true, "completed quest truncation is marked")
	check(latest().completedQuests.ids[4000] == 4000, "the cap keeps the first ids")
end)

H.register("capture", "completed_quests_error", function()
	load_addon()
	C_QuestLog.GetAllCompletedQuestIDs = function()
		error("quest db down")
	end
	api.slash()
	check(type(latest()) == "table", "a throwing completed quest API still writes")
	check(latest().completedQuests.count == 0, "a throwing completed quest API leaves an empty list")
end)

H.register("capture", "prices_missing_auctionator", function()
	load_addon()
	Auctionator = { API = {} }
	api.slash()
	check(latest().prices == nil, "Auctionator without v1 omits prices")
	Auctionator = {
		API = {
			v1 = {},
		},
	}
	api.slash()
	check(latest().prices == nil, "Auctionator v1 without price functions omits prices")
	check(type(latest().priceCoverage) == "table", "coverage is exported without price rows")
	check(latest().priceCoverage.providerPresent == false, "v1 without price functions is provider absent")
	check(type(latest().wealth) == "table", "wealth is still recorded")
	check(latest().wealth.gold == 12345, "wealth gold without prices")
	check(latest().wealth.incomplete ~= true, "present cash is not incomplete")
end)

H.register("capture", "prices_and_wealth", function()
	load_addon()
	api.install_auctionator()
	api.tradeSkillReady = true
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
		},
		bagSlotCounts = { purchasedTab1 = { bag = 6, numSlots = 4 } },
		purchasedTabIDs = { 6 },
		cachedAt = "2001-01-01T00:00:00Z",
		cachedServerTime = 2,
	}
	api.slash()
	local snap = latest()
	check(type(snap.prices) == "table", "prices section is present")
	check(snap.prices.source == "Auctionator", "prices source")
	check(snap.prices.fromCache == false, "live prices are not from cache")
	check_dense(snap.prices.items, "prices.items")
	check_dense(snap.equipment, "equipment after prices")
	check(type(snap.wealth.equipment) == "table" and snap.wealth.equipment.boundCount == 2, "wealth.equipment stays a group")
	local linen = find_price(snap.prices.items, 2589)
	check(linen ~= nil and linen.unitPrice == 1234 and linen.age == 0, "bag item auction price")
	check(linen.vendorPrice == 13, "bag item vendor price")
	local head = find_price(snap.prices.items, 11111)
	check(head ~= nil and head.unitPrice == 50000 and head.age == 2, "equipment auction price")
	check(find_price(snap.prices.items, 1700) ~= nil, "weapon auction price")
	check(find_price(snap.prices.items, 6948) ~= nil and find_price(snap.prices.items, 6948).vendorPrice == 0, "bank vendor price")
	check(find_price(snap.prices.items, 6218) ~= nil, "recipe product price")
	check(find_price(snap.prices.items, 6217) ~= nil, "recipe reagent price")
	check(find_price(snap.prices.items, 10940) ~= nil, "enchant reagent price")
	check(snap.wealth.gold == 12345, "wealth gold")
	check(snap.wealth.bags.value == 24680, "bag value is count times unit price")
	check(snap.wealth.bags.priced == 1, "one priced bag item")
	check(snap.wealth.equipment.value == 0, "soulbound equipment stays unpriced without a verified sell value")
	check(snap.wealth.equipment.boundValue == 0, "bound value ignores Auctionator merchant buy prices")
	check(snap.wealth.equipment.boundCount == 2, "two bound equipment slots")
	check(snap.wealth.bank.fromCache == true, "bank wealth fromCache follows the bank section")
	check(snap.wealth.bank.boundCount == 1, "hearthstone is bound")
	check(snap.wealth.bank.value == 0, "hearthstone without a verified sell value is unpriced")
	check(snap.wealth.bank.priced == 0, "Auctionator vendor zero is not a priced sell value")
	check(snap.wealth.itemsValue == 24680, "itemsValue is bags plus unpriced bound slots")
	check(snap.wealth.boundValue == 0, "boundValue needs a verified sell value")
	check(snap.wealth.total == 37025, "total is gold plus itemsValue")
	check(snap.wealth.priced == 1, "only auction-priced unbound bags count without sell values")
	check(type(snap.priceCoverage) == "table", "price coverage is on the snapshot")
	check(snap.priceCoverage.providerPresent == true, "Auctionator is present")
	check(snap.priceCoverage.priced == 1, "coverage priced matches wealth")
	check(snap.priceCoverage.unpriced == snap.wealth.unpriced, "coverage unpriced matches wealth")
	check(snap.priceCoverage.staleAfterDays == 7, "coverage stale threshold")
	check(snap.priceCoverage.queried >= 4, "owned IDs were queried")
	check(find_price(snap.prices.items, 6218) ~= nil, "recipe rows stay on the price list")
end)

H.register("capture", "unbound_equipment_uses_auction_price", function()
	load_addon()
	api.install_auctionator()
	api.inventoryBound[16] = false
	api.slash()
	local snap = latest()
	local weapon = find_equip(snap.equipment, 16)
	check(weapon ~= nil and weapon.bound == false, "unbound weapon stores bound false")
	check(snap.wealth.equipment.boundCount == 1, "only soulbound gear is counted as bound")
	check(snap.wealth.equipment.boundValue == 0, "soulbound helm has no verified sell value")
	check(snap.wealth.equipment.value == 8000, "unbound weapon uses auction price")
end)

H.register("capture", "prices_logout_cache", function()
	load_addon()
	api.install_auctionator()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	check(latest().prices.fromCache == false, "login prices are live")
	local cachedAt = latest().capturedAt
	Auctionator = nil
	api.degrade_logout()
	api.fire("PLAYER_LOGOUT")
	local snap = latest()
	check(snap.trigger == "logout", "logout still writes")
	check(type(snap.prices) == "table", "logout restores cached prices")
	check(snap.prices.fromCache == true, "logout prices are fromCache")
	check(snap.prices.cachedAt == cachedAt, "prices cachedAt is the live capture")
	check(find_price(snap.prices.items, 2589) ~= nil, "logout keeps the linen price")
	check(snap.wealth.bags.value == 0, "confirmed empty bags are not valued from cache")
end)

H.register("capture", "prices_logout_keeps_omitted", function()
	load_addon()
	api.install_auctionator()
	api.numSlots[0] = 260
	api.container[0] = {}
	local i = 1
	while i <= 260 do
		local itemId = 20000 + i
		api.container[0][i] = {
			itemID = itemId,
			stackCount = 1,
			quality = 1,
			hyperlink = "item:" .. itemId,
			isBound = false,
		}
		api.auctionPrices[itemId] = 1
		i = i + 1
	end
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local live = latest()
	check(live.priceCoverage.capOmitted == 0, "owned rows are not cap omissions")
	check(live.priceCoverage.queried >= 260, "queried includes every owned ID")
	local omitted = live.priceCoverage.omitted
	local queried = live.priceCoverage.queried
	Auctionator = nil
	api.degrade_logout()
	api.fire("PLAYER_LOGOUT")
	local snap = latest()
	check(snap.trigger == "logout", "logout still writes")
	check(snap.prices.fromCache == true, "logout restores cached prices")
	check(snap.priceCoverage.omitted == omitted, "logout coverage keeps omitted")
	check(snap.priceCoverage.queried == queried, "logout coverage keeps queried")
	check(snap.priceCoverage.providerPresent == true, "cached prices still count as present")
end)

H.register("capture", "prices_cap", function()
	load_addon()
	api.install_auctionator()
	api.numSlots[0] = 260
	api.container[0] = {}
	local i = 1
	while i <= 260 do
		local itemId = 20000 + i
		api.container[0][i] = {
			itemID = itemId,
			stackCount = 1,
			quality = 1,
			hyperlink = "item:" .. itemId,
			isBound = false,
		}
		api.auctionPrices[itemId] = 1
		i = i + 1
	end
	api.slash()
	check(find_price(latest().prices.items, 20260) ~= nil, "the 260th bag item is still quoted")
	check(latest().priceCoverage.cap == 250, "coverage cap stays 250")
	check(latest().priceCoverage.queried >= 260, "queried count includes every owned ID")
	check(latest().priceCoverage.capOmitted == 0, "owned rows are not cap omissions")
end)

H.register("capture", "toc_module_loading", function()
	local companion = toc_lua_files(root .. "/Huck/Huck.toc")
	check(#companion >= 2, "companion toc lists lua files")
	check(companion[1] == "Identity.lua", "companion toc loads Identity.lua first")
	check(companion[2] == "Capture.lua", "companion toc then loads Capture.lua")
	check(companion[3] == "DisenchantTable.lua", "companion toc then loads DisenchantTable.lua")
	check(companion[4] == "Telemetry.lua", "companion toc then loads Telemetry.lua")
	check(companion[5] == "LedgerCapture.lua", "companion toc then loads LedgerCapture.lua")
	check(companion[6] == "ItemMetadata.lua", "companion toc then loads ItemMetadata.lua")
	check(companion[7] == "ItemTreeBridge.lua", "companion toc then loads ItemTreeBridge.lua")
	check(companion[8] == "JournalatorBridge.lua", "companion toc then loads JournalatorBridge.lua")
	check(companion[9] == "Theme.lua", "companion toc then loads Theme.lua")
	check(companion[10] == "Themes/TextureFit.lua", "companion toc then loads Themes/TextureFit.lua")
	check(companion[11] == "Themes/BiomeChrome.lua", "companion toc then loads Themes/BiomeChrome.lua")
	check(companion[12] == "Themes/Bronze.lua", "companion toc then loads Themes/Bronze.lua")
	check(companion[13] == "Themes/Elwynn.lua", "companion toc then loads Themes/Elwynn.lua")
	check(companion[14] == "Themes/Northrend.lua", "companion toc then loads Themes/Northrend.lua")
	check(companion[15] == "Themes/Stranglethorn.lua", "companion toc then loads Themes/Stranglethorn.lua")
	check(companion[16] == "Themes/UnGoro.lua", "companion toc then loads Themes/UnGoro.lua")
	check(companion[17] == "Themes/Blackrock.lua", "companion toc then loads Themes/Blackrock.lua")
	check(companion[18] == "Themes/Ashenvale.lua", "companion toc then loads Themes/Ashenvale.lua")
	check(companion[19] == "Themes/ThemeMotion.lua", "companion toc then loads Themes/ThemeMotion.lua")
	check(companion[20] == "SettingsDrawer.lua", "companion toc then loads SettingsDrawer.lua")
	check(companion[21] == "Chart.lua", "companion toc then loads Chart.lua")
	check(companion[22] == "Overview.lua", "companion toc then loads Overview.lua")
	check(companion[23] == "Items.lua", "companion toc then loads Items.lua")
	check(companion[24] == "Character.lua", "companion toc then loads Character.lua")
	check(companion[25] == "Ledger.lua", "companion toc then loads Ledger.lua")
	check(companion[26] == "Advice.lua", "companion toc then loads Advice.lua")
	check(companion[27] == "Tooltip.lua", "companion toc then loads Tooltip.lua")
	check(companion[28] == "Dashboard.lua", "companion toc then loads Dashboard.lua")
	check(companion[29] == "SampleData.lua", "companion toc then loads SampleData.lua")
	check(companion[30] == "Shots.lua", "companion toc then loads Shots.lua")
	check(companion[31] == "LivePanel.lua", "companion toc then loads LivePanel.lua")
	check(companion[32] == "SelfCheck.lua", "companion toc then loads SelfCheck.lua")
	check(companion[33] == "Huck.lua", "companion toc then loads Huck.lua")
	check(#companion == 33, "companion toc loads 33 modules without Plan.lua")
	local companionForever = toc_lua_files(root .. "/Huck/Huck_Forever.toc")
	check(#companionForever == #companion, "forever toc lists the same number of lua files")
	local tocText = read_file(root .. "/Huck/Huck.toc")
	local tocForeverText = read_file(root .. "/Huck/Huck_Forever.toc")
	check(tocText == tocForeverText, "Huck.toc and Huck_Forever.toc are byte-identical")
	for i = 1, #companion do
		check(companionForever[i] == companion[i], "Huck_Forever.toc matches Huck.toc entry " .. tostring(i))
	end
	check(string.find(tocText or "", "Journalator, Journalator_Statistics", 1, true) ~= nil, "Huck.toc OptionalDeps lists Journalator and Journalator_Statistics")
	check(string.find(tocForeverText or "", "Journalator, Journalator_Statistics", 1, true) ~= nil, "Huck_Forever.toc OptionalDeps lists Journalator and Journalator_Statistics")
	if read_file(root .. "/ForeverProbe/ForeverProbe.toc") ~= nil then
		local probe = toc_lua_files(root .. "/ForeverProbe/ForeverProbe.toc")
		check(#probe >= 3, "probe toc lists lua files")
		check(probe[1] == "Ledger.lua", "probe toc loads Ledger.lua first")
		check(probe[2] == "Disenchant.lua", "probe toc then loads Disenchant.lua")
		check(probe[3] == "ForeverProbe.lua", "probe toc then loads ForeverProbe.lua")
		local probeForever = toc_lua_files(root .. "/ForeverProbe/ForeverProbe_Forever.toc")
		check(#probeForever == #probe, "probe forever toc lists the same number of lua files")
		local probeTocText = read_file(root .. "/ForeverProbe/ForeverProbe.toc")
		local probeForeverTocText = read_file(root .. "/ForeverProbe/ForeverProbe_Forever.toc")
		check(probeTocText == probeForeverTocText, "ForeverProbe.toc and ForeverProbe_Forever.toc are byte-identical")
		for i = 1, #probe do
			check(probeForever[i] == probe[i], "ForeverProbe_Forever.toc matches ForeverProbe.toc entry " .. tostring(i))
		end
	end
end)

H.register("capture", "frame_independence", function()
	api.reset()
	local first = 0
	local second = 0
	local a = CreateFrame("Frame")
	local b = CreateFrame("Frame")
	a:RegisterEvent("PLAYER_MONEY")
	b:RegisterEvent("PLAYER_MONEY")
	b:RegisterEvent("PLAYER_XP_UPDATE")
	a:SetScript("OnEvent", function()
		first = first + 1
	end)
	b:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_MONEY" then
			second = second + 10
		elseif event == "PLAYER_XP_UPDATE" then
			second = second + 100
		end
	end)
	api.fire("PLAYER_MONEY")
	check(first == 1, "first frame received PLAYER_MONEY")
	check(second == 10, "second frame received PLAYER_MONEY with its own handler")
	api.fire("PLAYER_XP_UPDATE")
	check(first == 1, "first frame did not receive an unregistered event")
	check(second == 110, "second frame received PLAYER_XP_UPDATE")
	a:SetScript("OnEvent", function()
		first = first + 7
	end)
	api.fire("PLAYER_MONEY")
	check(first == 8, "replacing one OnEvent does not change the other frame")
	check(second == 120, "second frame handler is unchanged")
end)

H.register("capture", "event_dispatch_all_frames", function()
	load_addon()
	local extra = 0
	local frame = CreateFrame("Frame")
	frame:RegisterEvent("PLAYER_REGEN_DISABLED")
	frame:SetScript("OnEvent", function()
		extra = extra + 1
	end)
	api.fire("PLAYER_REGEN_DISABLED")
	check(extra == 1, "additional frame receives a registered event")
	check(api.registered.PLAYER_REGEN_DISABLED == true, "companion registration is still visible")
	api.fire("BAG_UPDATE")
	check(extra == 1, "additional frame ignores events it did not register")
	check(latest() == nil, "unregistered BAG_UPDATE still does not snapshot")
end)

H.register("capture", "denied_table_access", function()
	load_addon()
	local info = api.container[0][1]
	api.deniedTables[info] = true
	api.slash()
	local snap = latest()
	check(type(snap) == "table", "denied table still writes a snapshot")
	if type(snap) ~= "table" then
		return
	end
	check(has_item(snap.bags.items, 2589) == false, "denied bag item table is omitted")
	check(snap.bags.bagSlotCounts.Backpack.numSlots == 4, "bag slot count is still stored")
end)

H.register("capture", "secret_table_access", function()
	load_addon()
	local info = api.container[0][1]
	api.secretTables[info] = true
	api.slash()
	local snap = latest()
	check(type(snap) == "table", "secret table still writes a snapshot")
	if type(snap) ~= "table" then
		return
	end
	check(has_item(snap.bags.items, 2589) == false, "secret bag item table is omitted")
	check(snap.character.name == "Richard", "other sections remain")
end)

H.register("capture", "failed_bag_enumeration_uses_cache", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.containerEnumerate = false
	api.fire("PLAYER_LOGOUT")
	local snap = latest()
	check(snap.bags.fromCache == true, "failed bag enumeration restores last-good bags")
	check(has_item(snap.bags.items, 2589), "cached bag item is restored after failed enumeration")
end)

H.register("capture", "capture_select_prefs_and_stamps", function()
	load_addon()
	check(type(HuckCapture) == "table", "Capture module loaded")
	check(HuckCapture.view == nil, "live view slot starts empty")
	check(HuckCapture.Select().source == "none", "no matching capture is none")
	check(HuckCapture.Status().identityOk == true, "default fixture identity is readable")

	local iso = date("!%Y-%m-%dT%H:%M:%SZ", api.serverTime)
	check(HuckCapture.StampCompare(iso, nil, nil, api.serverTime) == "same", "ISO UTC matches epoch seconds")
	check(HuckCapture.StampCompare(nil, api.serverTime, iso, nil) == "same", "epoch seconds match ISO UTC")
	check(HuckCapture.StampCompare(iso, api.serverTime, iso, api.serverTime) == "same", "matching ISO and epoch stay same")
	check(HuckCapture.StampCompare(iso, api.serverTime, iso, api.serverTime + 60) == "split", "different epochs are a split")
	check(HuckCapture.StampCompare(nil, nil, iso, api.serverTime) == "unknown", "missing metadata is unknown")
	check(HuckCapture.StampCompare("not-a-stamp", nil, iso, api.serverTime) == "unknown", "unparseable ISO is unknown")
	check(HuckCapture.StampCompare("not-a-stamp", api.serverTime, iso, api.serverTime) == "same", "epoch still matches when ISO is junk")

	api.level = 31
	check(HuckOverview.Model().showLevellingStrip == true, "Overview below 60 shows levelling strip")

	api.level = 60
	check(HuckOverview.Model().showLevellingStrip ~= true, "Overview at 60 hides levelling strip")

	api.level = nil
	check(HuckOverview.Model().showLevellingStrip ~= true, "Overview with no level hides levelling strip")
	api.level = 22

	HuckDB.ui.characters = {
		["bad"] = { name = "Richard", realm = "Everlook", homeMode = "raid", savingsGoalGold = -3 },
		["also"] = "not a table",
	}
	local goal = HuckCapture.SavingsGoal()
	check(goal.gold == 100, "non-positive gold uses the default 100g")
	check(goal.source == "default", "invalid gold is the default source")
	check(goal.label == "Likely", "default goal is labelled Likely")

	HuckCapture.SetSavingsGoalGold(40)
	HuckCapture.SetSavingsGoalGold(0)
	HuckCapture.SetSavingsGoalGold(-1)
	HuckCapture.SetSavingsGoalGold(1.5)
	HuckCapture.SetSavingsGoalGold("40")
	goal = HuckCapture.SavingsGoal()
	check(goal.gold == 40, "invalid goal writes are rejected")
	check(goal.source == "override", "accepted 40g is an override")
	reload_addon()
	goal = HuckCapture.SavingsGoal()
	check(goal.gold == 40, "savings goal survives reload")
	check(goal.copper == 400000, "savings goal copper is whole gold")

	api.name = "Other"
	api.guid = "Player-1-00000002"
	goal = HuckCapture.SavingsGoal()
	check(goal.gold == 100, "other character does not inherit the savings goal")
	check(HuckCapture.Select().source == "none", "identity switch has no matching view")
	HuckCapture.SetSavingsGoalGold(25)
	api.name = "Richard"
	api.guid = "Player-1-00000001"
	goal = HuckCapture.SavingsGoal()
	check(goal.gold == 40, "original character keeps its savings goal")

	HuckCapture.ResetSavingsGoal()
	goal = HuckCapture.SavingsGoal()
	check(goal.gold == 100, "reset restores the default 100g")
	check(goal.source == "default", "reset omits the override")
	check(goal.label == "Likely", "reset restores the Likely label")

	local beforeChars = HuckDB.ui.characters
	api.name = nil
	HuckCapture.SetSavingsGoalGold(12)
	check(HuckDB.ui.characters == beforeChars, "unreadable identity does not write prefs")
	check(HuckCapture.Select().source == "none", "unreadable identity has no live view")
	check(HuckCapture.Status().identityOk ~= true, "unreadable identity is reported")
	api.name = "Richard"

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	check(HuckCapture.Select().source == "live", "login seed plus collect selects the live view")
	HuckCapture.view = nil
	check(HuckCapture.Select().source == "saved", "matching saved snapshot is selected when live view is empty")
	local saved = latest()
	HuckCapture.view = {
		identity = { name = "Richard", realm = "Everlook", normalizedRealm = "Everlook" },
		wealthGroup = {
			character = { name = "Richard", realm = "Everlook", money = 50, level = 31 },
			equipment = {},
			bags = { enumerated = true, items = {} },
			wealth = { gold = 50, itemsValue = 0, total = 50 },
			capturedAt = saved.capturedAt,
			serverTime = saved.serverTime,
			state = "live",
		},
		adviceState = "ok",
		captureKind = "live",
	}
	local selected = HuckCapture.Select()
	check(selected.source == "live", "matching live view beats the saved snapshot")
	check(selected.snapshot.wealth.gold == 50, "live select assembles the wealth group")
	check(selected.snapshot.trigger == nil, "live select does not invent a trigger")
	check(latest() == saved, "live select does not overlay HuckDB.latest")
	HuckCapture.view = nil

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	local bagTime = latest().serverTime
	selected_snapshot().bags.cachedAt = nil
	selected_snapshot().bags.cachedServerTime = bagTime
	HuckOverview.Refresh()
	check(HuckOverview.lastModel.timingCue == nil or HuckOverview.lastModel.timingCue == "", "ISO cash and epoch bags of the same instant have no split cue")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local peekUnknown = HuckTelemetry.Peek
	HuckTelemetry.Peek = function()
		local session = peekUnknown(nil, nil)
		if type(session) ~= "table" then
			return session
		end
		local copy = {}
		for key, value in pairs(session) do
			copy[key] = value
		end
		copy.moneyAt = "not-a-stamp"
		return copy
	end
	selected_snapshot().bags.fromCache = true
	selected_snapshot().bags.cachedAt = "also-not-a-stamp"
	selected_snapshot().bags.cachedServerTime = nil
	api.slash("show")
	check(
		HuckOverview.lastModel.timingCue == "Capture time comparison unknown",
		"unparseable cash and bag times report unknown comparison"
	)
	HuckTelemetry.Peek = peekUnknown

	load_addon()
	HuckCapture.SetSavingsGoalGold(40)
	local charsBeforeDemo = {}
	for key, row in pairs(HuckDB.ui.characters) do
		charsBeforeDemo[key] = row
	end
	api.slash("shots demo")
	HuckCapture.SetSavingsGoalGold(12)
	HuckCapture.ResetSavingsGoal()
	local demoGoal = HuckCapture.SavingsGoal()
	check(demoGoal.source == "demo", "demo uses a synthetic savings target")
	check(demoGoal.gold == 100, "demo target is 100g")
	check(demoGoal.label == "Likely", "demo target is labelled Likely")
	for key, row in pairs(HuckDB.ui.characters) do
		local before = charsBeforeDemo[key]
		check(type(before) == "table", "demo does not add character prefs")
		if type(before) == "table" and type(row) == "table" then
			check(row.savingsGoalGold == before.savingsGoalGold, "demo does not rewrite savingsGoalGold")
		end
	end
	check(HuckCapture.Select().source == "demo", "demo select uses the demo capture")
	check(HuckFrame ~= nil, "demo keeps the dashboard window")
	drive_shots()
end)

H.register("capture", "live_scheduler", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local beforeHistory = history_count()
	local beforeTel = telemetry_snapshot_count()
	local beforeLedger = ledger_export_stamp()
	local beforeReload = api.reloadCount
	api.money = api.money + 250
	api.fire("PLAYER_MONEY")
	api.flush()
	check(history_count() == beforeHistory, "money live refresh does not append history")
	check(telemetry_snapshot_count() == beforeTel, "money live refresh does not record a telemetry snapshot")
	check(ledger_export_stamp() == beforeLedger, "money live refresh does not replace ledger")
	check(api.reloadCount == beforeReload, "money live refresh does not reload")
	local selected = HuckCapture.Select()
	check(selected.source == "live", "money refresh publishes a live view")
	check(selected.snapshot.character.money == api.money, "money-only refresh updates the wallet")
	check(type(selected.wealthGroup.bags) == "table", "money-only refresh rereads bags")
	check(type(selected.wealthGroup.equipment) == "table", "money-only refresh rereads gear")
	check(
		HuckCapture.StampCompare(
			selected.wealthGroup.capturedAt,
			selected.wealthGroup.serverTime,
			nil,
			selected.wealthGroup.serverTime
		) == "same",
		"money-only cash and inventory share the group stamp"
	)

	local priorAt = selected.wealthGroup.capturedAt
	api.containerEnumerate = false
	HuckCapture.Request({ "bags" }, { immediate = true })
	check(HuckCapture.view.wealthGroup.capturedAt == priorAt, "failed bag read keeps the prior group time")
	check(HuckCapture.view.wealthGroup.state == "cached", "failed bag read is cached")
	api.containerEnumerate = true
	api.container[0] = {}
	HuckCapture.Request({ "bags" }, { immediate = true })
	check(HuckCapture.view.wealthGroup.state == "live", "empty enumerated bags are a live group")
	check(HuckCapture.view.wealthGroup.bags.enumerated == true, "known empty bags stay enumerated")
	check(#HuckCapture.view.wealthGroup.bags.items == 0, "known empty bags publish no items")

	priorAt = HuckCapture.view.wealthGroup.capturedAt
	api.inventoryFail = true
	HuckCapture.Request({ "equipment" }, { immediate = true })
	check(HuckCapture.view.wealthGroup.capturedAt == priorAt, "failed equipment read keeps the prior group time")
	check(HuckCapture.view.wealthGroup.state == "cached", "failed equipment read is cached")
	api.inventoryFail = false
	HuckCapture.Request({ "equipment" }, { immediate = true })
	check(HuckCapture.view.wealthGroup.state == "live", "successful equipment read republishes the group")

	load_addon()
	api.canViewBank = true
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	beforeHistory = history_count()
	api.inCombat = true
	api.fire("PLAYER_REGEN_DISABLED")
	open_bank()
	HuckCapture.Request({ "wallet" })
	api.flush()
	check(history_count() == beforeHistory, "combat holds the pending bank snapshot")
	check(HuckCapture.Status().deferred == "combat", "live refresh defers in combat")
	check(HuckCapture.Select().source == "live" or HuckCapture.Select().source == "saved", "combat keeps a retained source")
	api.inCombat = false
	api.fire("PLAYER_REGEN_ENABLED")
	api.flush()
	check(history_count() == beforeHistory + 1, "regen pays the pending bank snapshot")
	check(latest().trigger == "bank_open", "live work does not steal the pending bank request")
	check(HuckCapture.Select().source == "live", "regen also pays the live refresh")
	check(api.reloadCount == 0, "bank regen does not reload")
end)

H.register("capture", "live_event_families", function()
	load_addon()
	check(api.registered.BAG_UPDATE ~= true, "BAG_UPDATE stays unregistered until the family is confirmed")
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local beforeHistory = history_count()
	HuckCapture.SetFamilyEnabled("bags", true)
	HuckCapture.SetFamilyEnabled("equipment", true)
	HuckCapture.SetFamilyEnabled("quests", true)
	HuckCapture.SetFamilyEnabled("skills", true)
	check(api.registered.BAG_UPDATE == true, "enabling the bags family registers BAG_UPDATE")
	api.inventory[1] = nil
	api.container[0][2] = {
		itemID = 11111,
		stackCount = 1,
		quality = 2,
		hyperlink = "item:11111",
		isBound = true,
	}
	HuckCapture.Request({ "all" }, { immediate = true })
	check(bag_has(HuckCapture.Select().snapshot.bags.items, 11111) == true, "helm starts in bags")
	local helm = find_equip(HuckCapture.Select().snapshot.equipment, 1)
	check(helm == nil or helm.itemId ~= 11111, "helm is not equipped yet")
	api.inventory[1] = "item:11111"
	api.container[0][2] = nil
	api.fire("BAG_UPDATE")
	api.fire("PLAYER_EQUIPMENT_CHANGED")
	api.flush()
	check(history_count() == beforeHistory, "bag and gear events do not snapshot")
	local selected = HuckCapture.Select()
	check(bag_has(selected.snapshot.bags.items, 11111) ~= true, "bag-to-gear move leaves the bag")
	helm = find_equip(selected.snapshot.equipment, 1)
	check(helm ~= nil and helm.itemId == 11111, "bag-to-gear move equips the item")
	local bagCopies = 0
	if bag_has(selected.snapshot.bags.items, 11111) then
		bagCopies = 1
	end
	local gearCopies = 0
	if helm ~= nil and helm.itemId == 11111 then
		gearCopies = 1
	end
	check(bagCopies + gearCopies == 1, "bag-to-gear does not drop or double-count the item")
	check(type(selected.snapshot.wealth) == "table", "bag-to-gear publishes wealth")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	HuckCapture.SetFamilyEnabled("bags", true)
	HuckCapture.Request({ "wallet" }, { immediate = true })
	local pub = HuckCapture.publishCount or 0
	local n = 1
	while n <= 8 do
		api.fire("BAG_UPDATE")
		n = n + 1
	end
	api.flush()
	check((HuckCapture.publishCount or 0) == pub + 1, "a coalesced bag burst publishes one wealth group")
	check(history_count() == 1, "coalesced bag events still do not snapshot")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	HuckCapture.SetFamilyEnabled("bags", true)
	HuckCapture.Request({ "wallet" }, { immediate = true })
	local started = api.now
	pub = HuckCapture.publishCount or 0
	api.fire("BAG_UPDATE")
	api.flush()
	check((HuckCapture.publishCount or 0) == pub + 1, "sustained bag events publish after cadence")
	check(api.now - started >= HuckCapture.LIVE_CADENCE, "live publishes stay at least one cadence apart")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	HuckCapture.SetFamilyEnabled("quests", true)
	HuckCapture.SetFamilyEnabled("skills", true)
	api.quests[#api.quests + 1] = {
		isHeader = false,
		questLogIndex = 3,
		questID = 501,
		title = "The Second Quest",
		level = 5,
		difficultyLevel = 4,
	}
	local groupAt
	if type(HuckCapture.view) == "table" and type(HuckCapture.view.wealthGroup) == "table" then
		groupAt = HuckCapture.view.wealthGroup.capturedAt
	end
	api.fire("QUEST_LOG_UPDATE")
	api.flush()
	check(HuckCapture.view.wealthGroup.capturedAt == groupAt, "quest refresh does not move the wealth group time")
	check(HuckCapture.Select().snapshot.capturedAt == groupAt, "assembled capture keeps the wealth group time")
	local quests = HuckCapture.Select().snapshot.quests
	local foundQuest = false
	local q = 1
	while type(quests) == "table" and q <= #quests do
		if quests[q].questId == 501 then
			foundQuest = true
		end
		q = q + 1
	end
	check(foundQuest == true, "quest family refresh updates the live quests row")
	api.skills[#api.skills + 1] = {
		isHeader = false,
		skillID = 164,
		name = "Blacksmithing",
		rank = 50,
		maxRank = 75,
		modifier = 0,
		tempPoints = 0,
		skillLineCategoryID = 6,
		parentSkillLineID = 0,
	}
	api.fire("SKILL_LINES_CHANGED")
	api.flush()
	local skills = HuckCapture.Select().snapshot.skills
	local foundSkill = false
	local s = 1
	while type(skills) == "table" and s <= #skills do
		if skills[s].skillId == 164 then
			foundSkill = true
		end
		s = s + 1
	end
	check(foundSkill == true, "skill family refresh updates the live skills row")
	api.slash("show")
	click(HuckFrame.characterTab)
	local model = HuckCharacter.lastModel
	check(type(model) == "table", "Character tab reads the live capture")
	click(HuckFrame.itemsTab)
	check(type(HuckItems.lastModel) == "table", "Items tab reads the live capture")

	load_addon()
	api.fire("BAG_UPDATE")
	api.flush()
	check(latest() == nil, "BAG_UPDATE does not write a snapshot")
end)

H.register("capture", "item_metadata_capture", function()
	load_addon()
	check(type(HuckItemMetadata) == "table", "item metadata module loaded")
	check(HuckItemMetadata.SkillRequired(20) == 1, "requiredSkill for ilvl 20")
	check(HuckItemMetadata.SkillRequired(21) == 25, "requiredSkill for ilvl 21")
	check(HuckItemMetadata.SkillRequired(25) == 25, "requiredSkill for ilvl 25")
	check(HuckItemMetadata.SkillRequired(26) == 50, "requiredSkill for ilvl 26")
	check(HuckItemMetadata.SkillRequired(60) == 200, "requiredSkill for ilvl 60")
	check(HuckItemMetadata.SkillRequired(99) == 400, "known itemLevel outside bands still has requiredSkill")
	check(HuckDisenchantTable.SkillRequired(99) == nil, "table lookup stays nil outside bands")
	check(HuckItemMetadata.SkillRequired(nil) == nil, "missing itemLevel has no requiredSkill")
	check(api.registered.GET_ITEM_INFO_RECEIVED == true, "registers GET_ITEM_INFO_RECEIVED")

	local source = read_file(root .. "/Huck/ItemMetadata.lua")
	check(string.find(source, "CastSpell", 1, true) == nil, "item metadata does not cast")
	check(string.find(source, "not global GetItemInfo", 1, true) ~= nil, "module documents Forever C_Item path")

	load_addon()
	api.apply_forever_item_api_shape()
	api.itemInfo[22222] = {
		name = "Uncached Green Shoulders",
		quality = 2,
		itemLevel = 18,
		classID = 4,
		subclassID = 1,
		cached = false,
		equipLoc = "INVTYPE_SHOULDER",
	}
	api.container[0][2] = {
		itemID = 22222,
		stackCount = 1,
		quality = 2,
		hyperlink = "item:22222",
		isBound = false,
	}
	api.container[0][3] = {
		itemID = 22222,
		stackCount = 1,
		quality = 2,
		hyperlink = "item:22222:0:0:0:0:0:1",
		isBound = true,
	}
	api.itemInfo[55555] = {
		name = "Instant Only Spaulders",
		quality = 2,
		itemLevel = 17,
		classID = 4,
		subclassID = 1,
		cached = false,
		equipLoc = "INVTYPE_SHOULDER",
	}
	api.container[0][4] = {
		itemID = 55555,
		stackCount = 1,
		quality = 2,
		hyperlink = "item:55555",
		isBound = false,
	}
	local secretLevel = 37
	api.secrets[secretLevel] = true
	api.itemInfo[66666] = {
		name = "Secret Level Helm",
		quality = 2,
		itemLevel = secretLevel,
		classID = 4,
		subclassID = 1,
		cached = false,
		currentItemLevel = true,
		equipLoc = "INVTYPE_HEAD",
	}
	api.container[0][5] = {
		itemID = 66666,
		stackCount = 1,
		quality = 2,
		hyperlink = "item:66666",
		isBound = false,
	}
	api.itemInfo[77777] = {
		name = "Uncached Equipped Helm",
		quality = 2,
		itemLevel = 22,
		classID = 4,
		subclassID = 1,
		cached = false,
		currentItemLevel = true,
		equipLoc = "INVTYPE_HEAD",
	}
	api.inventory[1] = "item:77777"
	api.inventoryBound[1] = true
	api.numSlots[0] = 8
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local snap = latest()
	check(type(snap) == "table", "forever-shaped login writes a snapshot")
	local linen = find_bag_item(snap.bags.items, 2589)
	check(linen ~= nil and linen.ready == true, "linen is ready without global GetItemInfo")
	check(linen.itemLevel == 5, "linen itemLevel from GetCurrentItemLevel")
	check(linen.requiredSkill == 1, "linen requiredSkill")
	check(linen.classID == 7, "linen classID from C_Item.GetItemInfoInstant")
	local head = find_equip(snap.equipment, 1)
	check(head ~= nil and head.itemId == 77777, "uncached equipped helm is captured")
	check(head.ready ~= true, "itemLevel without quality stays pending")
	check(head.itemLevel == 22, "GetCurrentItemLevel is stored while pending")
	check(head.requiredSkill == 25, "requiredSkill is stored once itemLevel is known")
	check(head.classID == 4, "helm classID from instant")
	local weapon = find_equip(snap.equipment, 16)
	check(weapon ~= nil and weapon.ready == true, "equipped weapon is ready")
	check(weapon.itemLevel == 25, "weapon itemLevel")
	check(weapon.requiredSkill == 25, "weapon requiredSkill")
	check(weapon.classID == 2, "weapon classID")
	local pendingA = find_bag_item(snap.bags.items, 22222, 2)
	local pendingB = find_bag_item(snap.bags.items, 22222, 3)
	check(pendingA ~= nil and pendingA.ready ~= true, "uncached item stays pending")
	check(pendingB ~= nil and pendingB.ready ~= true, "second instance of the same itemId stays pending")
	check(pendingA ~= pendingB, "variant instances are distinct rows")
	check(pendingA.slot == 2 and pendingB.slot == 3, "variant identity keeps bag slots")
	check(pendingA.bound == false and pendingB.bound == true, "variant bind flags stay per instance")
	check(pendingA.itemLevel == nil, "uncached bag row without itemLevel stays pending")
	check(pendingA.requiredSkill == nil, "requiredSkill waits for itemLevel")
	check(pendingA.link ~= pendingB.link, "variant links are retained")
	local instantOnly = find_bag_item(snap.bags.items, 55555)
	check(instantOnly ~= nil and instantOnly.ready ~= true, "instant class without full data stays pending")
	check(instantOnly.classID == 4, "instant-only still records classID")
	local secretRow = find_bag_item(snap.bags.items, 66666)
	check(secretRow ~= nil and secretRow.itemLevel == nil, "secret itemLevel is omitted")
	check(secretRow.requiredSkill == nil, "secret itemLevel does not invent requiredSkill")
	check(secretRow.ready ~= true, "itemLevel without usable quality/level stays pending")
	check(#api.itemLoads >= 2, "RequestLoadItemDataByID was used")
	local wealthBefore = snap.wealth.itemsValue
	check(type(wealthBefore) == "number", "wealth is present with metadata fields")

	api.itemInfo[22222].cached = true
	api.fire("GET_ITEM_INFO_RECEIVED", 22222, true)
	pendingA = find_bag_item(latest().bags.items, 22222, 2)
	pendingB = find_bag_item(latest().bags.items, 22222, 3)
	check(pendingA.ready == true, "GET_ITEM_INFO_RECEIVED marks the first instance ready")
	check(pendingB.ready == true, "GET_ITEM_INFO_RECEIVED marks the second instance ready")
	check(pendingA.itemLevel == 18, "callback fills itemLevel")
	check(pendingA.requiredSkill == 1, "callback computes requiredSkill from itemLevel")
	check(pendingA.quality == 2, "callback fills quality")
	check(latest().wealth.itemsValue == wealthBefore, "filling metadata does not change valuation")

	api.container[0][2] = {
		itemID = 1700,
		stackCount = 1,
		quality = 3,
		hyperlink = "item:1700",
		isBound = false,
	}
	api.itemInfo[44444] = {
		name = "Moved Bracers",
		quality = 2,
		itemLevel = 16,
		classID = 4,
		subclassID = 1,
		cached = false,
		currentItemLevel = true,
	}
	api.container[0][3] = {
		itemID = 44444,
		stackCount = 1,
		hyperlink = "item:44444",
		isBound = false,
	}
	api.itemInfo[55555].cached = true
	api.fire("GET_ITEM_INFO_RECEIVED", 55555, true)
	instantOnly = find_bag_item(latest().bags.items, 55555)
	check(instantOnly.ready == true, "later GET_ITEM_INFO_RECEIVED fills instant-only pending rows")
	check(instantOnly.itemLevel == 17, "full load supplies itemLevel")
	check(instantOnly.requiredSkill == 1, "loaded itemLevel yields requiredSkill")
	pendingB = find_bag_item(latest().bags.items, 22222, 3)
	check(pendingB.itemId == 22222, "bag movement does not rewrite the captured instance")
	check(pendingB.itemLevel == 18, "moved slot does not steal another item's itemLevel")

	api.slash()
	local movedPending = find_bag_item(latest().bags.items, 44444)
	check(movedPending ~= nil and movedPending.ready ~= true, "item captured while uncached stays pending")
	check(movedPending.itemLevel == 16, "pending capture stored itemLevel from its original slot")
	api.container[0][3] = {
		itemID = 1700,
		stackCount = 1,
		quality = 3,
		hyperlink = "item:1700",
		isBound = false,
	}
	api.itemInfo[44444].cached = true
	api.fire("GET_ITEM_INFO_RECEIVED", 44444, true)
	movedPending = find_bag_item(latest().bags.items, 44444)
	check(movedPending.itemId == 44444, "callback still updates the captured itemId")
	check(movedPending.itemLevel ~= 25, "callback does not read the new occupant itemLevel")
	check(movedPending.itemLevel == 16, "callback keeps the original instance itemLevel")
	check(movedPending.requiredSkill == 1, "stored itemLevel still yields requiredSkill")
	check(movedPending.ready == true, "callback can mark ready from stored itemLevel plus quality")

	api.itemInfo[88888] = {
		name = "Vacated Spaulders",
		quality = 2,
		itemLevel = 19,
		classID = 4,
		subclassID = 1,
		cached = false,
	}
	api.container[0][7] = {
		itemID = 88888,
		stackCount = 1,
		quality = 2,
		hyperlink = "item:88888",
		isBound = false,
	}
	api.slash()
	local vacated = find_bag_item(latest().bags.items, 88888)
	check(vacated ~= nil and vacated.ready ~= true, "item without itemLevel stays pending")
	check(vacated.itemLevel == nil, "uncached capture without GetCurrentItemLevel omits itemLevel")
	check(vacated.requiredSkill == nil, "requiredSkill stays omitted without itemLevel")
	api.container[0][7] = {
		itemID = 1700,
		stackCount = 1,
		quality = 3,
		hyperlink = "item:1700",
		isBound = false,
	}
	api.itemInfo[88888].cached = true
	api.fire("GET_ITEM_INFO_RECEIVED", 88888, true)
	vacated = find_bag_item(latest().bags.items, 88888)
	check(vacated.itemId == 88888, "callback still finds the vacated itemId")
	check(vacated.ready ~= true, "callback without location itemLevel stays pending")
	check(vacated.itemLevel == nil, "does not invent itemLevel after the slot moved")
	check(vacated.requiredSkill == nil, "requiredSkill stays omitted when itemLevel was never captured")

	api.itemInfo[33333] = {
		name = "Failed Dagger",
		quality = 2,
		itemLevel = 16,
		classID = 2,
		cached = false,
	}
	api.container[0][6] = {
		itemID = 33333,
		stackCount = 1,
		quality = 2,
		hyperlink = "item:33333",
		isBound = false,
	}
	api.slash()
	local failed = find_bag_item(latest().bags.items, 33333)
	check(failed ~= nil and failed.ready ~= true, "new uncached item starts pending")
	api.fire("GET_ITEM_INFO_RECEIVED", 33333, false)
	failed = find_bag_item(latest().bags.items, 33333)
	check(failed.failed == true, "unsuccessful item data load is failed")
	check(failed.failReason == "failed_load", "load failure uses failed_load")

	local genBefore = HuckItemMetadata.ScanGeneration()
	api.name = "Nobody"
	api.realm = "Elsewhere"
	api.itemInfo[33333].cached = true
	api.fire("GET_ITEM_INFO_RECEIVED", 33333, true)
	failed = find_bag_item(latest().bags.items, 33333)
	check(failed.failed == true, "late callback after character change is ignored")
	check(failed.ready ~= true, "character change does not mark the previous row ready")
	check(HuckItemMetadata.ScanGeneration() == genBefore, "callback without PEW does not start a new scan")

	load_addon()
	api.apply_forever_item_api_shape()
	api.numSlots[0] = 26
	api.container[0] = {
		[1] = {
			itemID = 2589,
			stackCount = 20,
			quality = 1,
			hyperlink = "item:2589",
			isBound = false,
		},
	}
	local n = 2
	while n <= 22 do
		local itemId = 30000 + n
		api.itemInfo[itemId] = {
			name = "Uncached " .. tostring(itemId),
			quality = 2,
			itemLevel = 18,
			classID = 4,
			cached = false,
		}
		api.container[0][n] = {
			itemID = itemId,
			stackCount = 1,
			quality = 2,
			hyperlink = "item:" .. tostring(itemId),
			isBound = false,
		}
		n = n + 1
	end
	api.itemLoads = {}
	api.slash()
	check(#api.itemLoads == HuckItemMetadata.MAX_REQUESTS, "item data requests are bounded")
	check(HuckItemMetadata.RequestCount() == HuckItemMetadata.MAX_REQUESTS, "request count matches the cap")
end)

H.register("capture", "unit_realm_fallback", function()
	load_addon()
	api.realm = ""
	api.normalizedRealm = ""
	api.unitRealm = "Everlook"
	local live = HuckIdentity.Live()
	check(live.unitRealm == "Everlook", "live identity keeps unitRealm")
	check(live.realm == "Everlook", "live realm falls back to unitRealm")
	check(live.normalizedRealm == "Everlook", "live normalizedRealm falls back to unitRealm")
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash()
	local snap = latest()
	check(snap.character.unitRealm == "Everlook", "snapshot stores unitRealm")
	check(snap.character.realm == "Everlook", "snapshot realm falls back to unitRealm")
	check(snap.character.normalizedRealm == "Everlook", "snapshot normalizedRealm falls back to unitRealm")
	local stream = HuckTelemetry.Peek(snap.character, snap.client)
	check(stream ~= nil, "telemetry still keys the character when GetRealmName is empty")
end)

H.register("capture", "register_event_helper", function()
	local files = toc_lua_files(root .. "/Huck/Huck.toc")
	check(#files > 0, "Huck toc lists lua files")
	local identity
	local i = 1
	while i <= #files do
		local name = files[i]
		local text = read_file(root .. "/Huck/" .. name)
		check(type(text) == "string", name .. " exists")
		if type(text) == "string" then
			check(string.find(text, ":RegisterEvent(", 1, true) == nil, name .. " does not call Frame:RegisterEvent directly")
			if name == "Identity.lua" then
				identity = text
			end
		end
		i = i + 1
	end
	check(type(identity) == "string", "Identity.lua is in the toc")
	check(string.find(identity, "function Identity.RegisterEvent", 1, true) ~= nil, "Identity.lua defines RegisterEvent")
	check(string.find(identity, "C_EventUtils", 1, true) ~= nil, "RegisterEvent consults C_EventUtils when present")

	load_addon()
	local calls = 0
	local fake = {
		RegisterEvent = function()
			calls = calls + 1
			error('Frame:RegisterEvent(): Attempt to register unknown event "NOPE"')
		end,
	}
	check(HuckIdentity.RegisterEvent(fake, "NOPE") == false, "helper returns false when RegisterEvent throws")
	check(calls == 1, "helper still attempts RegisterEvent without IsEventValid")
	check(HuckIdentity.RegisterEvent(nil, "PLAYER_LOGIN") == false, "helper rejects a nil frame")
	check(HuckIdentity.RegisterEvent(fake, "") == false, "helper rejects an empty event name")
	check(HuckIdentity.RegisterEvent(fake, nil) == false, "helper rejects a nil event name")

	C_EventUtils = {
		IsEventValid = function(event)
			return event ~= "NOPE"
		end,
	}
	calls = 0
	check(HuckIdentity.RegisterEvent(fake, "NOPE") == false, "helper returns false when IsEventValid is false")
	check(calls == 0, "helper does not call RegisterEvent when IsEventValid is false")
	local good = {
		RegisterEvent = function(self, event)
			self.event = event
		end,
	}
	check(HuckIdentity.RegisterEvent(good, "PLAYER_LOGIN") == true, "helper registers a valid event when IsEventValid is true")
	check(good.event == "PLAYER_LOGIN", "helper passes the event name through")
	C_EventUtils = nil
end)

H.register("capture", "unknown_events_do_not_abort_load", function()
	local loaded, err = pcall(function()
		load_lua_folder("Huck", "HuckDB", function()
			api.unknownEvents = {
				TRADE_SKILL_UPDATE = true,
				CRAFT_UPDATE = true,
				TRADESKILL_DATA_SOURCE_CHANGED = true,
			}
		end)
	end)
	check(loaded == true, "addon loads when TRADE_SKILL_UPDATE is unknown")
	if loaded ~= true then
		check(false, "load error: " .. tostring(err))
		return
	end
	check(api.registered.PLAYER_LOGIN == true, "still registers PLAYER_LOGIN")
	check(api.registered.TRADE_SKILL_SHOW == true, "still registers TRADE_SKILL_SHOW")
	check(api.registered.TRADE_SKILL_CLOSE == true, "still registers TRADE_SKILL_CLOSE")
	check(api.registered.CRAFT_SHOW == true, "still registers CRAFT_SHOW")
	check(api.registered.CRAFT_CLOSE == true, "still registers CRAFT_CLOSE")
	check(api.registered.TRADE_SKILL_UPDATE ~= true, "skips unknown TRADE_SKILL_UPDATE")
	check(api.registered.CRAFT_UPDATE ~= true, "skips unknown CRAFT_UPDATE")
	check(api.registered.TRADESKILL_DATA_SOURCE_CHANGED ~= true, "skips unknown TRADESKILL_DATA_SOURCE_CHANGED")
	check(api.registerAttempts.TRADE_SKILL_UPDATE == true, "attempts TRADE_SKILL_UPDATE when IsEventValid is absent")
	check(type(SlashCmdList) == "table" and type(SlashCmdList.HUCK) == "function", "slash command still registered")

	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.tradeSkillReady = true
	api.fire("TRADE_SKILL_SHOW")
	api.flush()
	local snap = latest()
	check(type(snap) == "table" and snap.trigger == "trade_skill", "TRADE_SKILL_SHOW still captures recipes")
	check(type(snap.recipes) == "table" and snap.recipes.scanned == true, "SHOW scan still marks recipes scanned")
	check(type(snap.recipes.items) == "table" and #snap.recipes.items > 0, "SHOW scan still stores recipe rows")

	api.unknownEvents.SKILL_LINES_CHANGED = true
	HuckCapture.SetFamilyEnabled("skills", true)
	check(api.registered.CHAT_MSG_SKILL == true, "family enable still registers known skill events")
	check(api.registered.SKILL_LINES_CHANGED ~= true, "family enable skips unknown SKILL_LINES_CHANGED")

	load_lua_folder("Huck", "HuckDB", function()
		api.unknownEvents = {
			TRADE_SKILL_UPDATE = true,
			CRAFT_UPDATE = true,
		}
		C_EventUtils = {
			IsEventValid = function(event)
				return api.unknownEvents[event] ~= true
			end,
		}
	end)
	check(api.registered.TRADE_SKILL_SHOW == true, "IsEventValid still registers TRADE_SKILL_SHOW")
	check(api.registered.TRADE_SKILL_UPDATE ~= true, "IsEventValid skips TRADE_SKILL_UPDATE")
	check(api.registerAttempts.TRADE_SKILL_UPDATE ~= true, "IsEventValid false does not call RegisterEvent")
	check(type(SlashCmdList.HUCK) == "function", "slash command still registered with IsEventValid")
end)

H.register("capture", "logout_zero_slot_bags_use_cache", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local live = latest()
	check(live.bags.enumerated == true, "a settled capture enumerates the bags")
	check(has_item(live.bags.items, 2589), "a settled capture holds the bag item")
	for bag in pairs(api.numSlots) do
		api.numSlots[bag] = 0
	end
	api.fire("PLAYER_LOGOUT")
	local snap = latest()
	check(snap.bags.fromCache == true, "a logout that reads zero bag slots restores last-good bags")
	check(has_item(snap.bags.items, 2589), "the cached bag item survives a zero-slot logout")
	check(type(snap.bags.cachedAt) == "string", "restored bags carry their capture time")
end)

do
local function test_logout_keeps_last_known_position()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local live = latest()
	check(live.location.uiMapId == api.mapId, "a settled capture has a map id")
	check(live.location.fromCache == false, "a live position is marked live")
	local mapId, x, y = api.mapId, api.x, api.y
	api.mapId = nil
	api.fire("PLAYER_LOGOUT")
	local snap = latest()
	check(snap.location.uiMapId == mapId, "logout keeps the last known map id")
	check(snap.location.x == x and snap.location.y == y, "logout keeps the last known coordinates")
	check(snap.location.fromCache == true, "a restored position is marked as cached")
	check(type(snap.location.cachedAt) == "string", "a restored position carries its capture time")
end

local function test_logout_position_is_not_reused_across_zones()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.mapId = nil
	api.zone = "Ironforge"
	api.fire("PLAYER_LOGOUT")
	local snap = latest()
	check(snap.location.zone == "Ironforge", "logout reports the zone it can still read")
	check(snap.location.uiMapId == nil, "a position from another zone is not reused")
	check(snap.location.fromCache ~= true, "an unrestored position is not marked as cached")
end

H.register("capture", "logout_keeps_last_known_position", test_logout_keeps_last_known_position)
H.register("capture", "logout_position_is_not_reused_across_zones", test_logout_position_is_not_reused_across_zones)
end

do
local function test_logout_inside_an_instance_stays_live()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.inInstance = true
	api.fire("PLAYER_LOGOUT")
	local snap = latest()
	check(snap.location.inInstance == true, "logout inside an instance reports the instance")
	check(snap.location.fromCache ~= true, "an instance position is not replaced by an older outdoor one")
	check(snap.location.uiMapId == nil, "instances still have no map id")
end

H.register("capture", "logout_inside_an_instance_stays_live", test_logout_inside_an_instance_stays_live)
end

do
local function test_logout_cached_character_values_carry_their_time()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.now = 600
	api.money = 12345 + 500
	api.fire("PLAYER_MONEY")
	-- At logout the client can report zero money and XP; the last observed values are used.
	api.money = 0
	api.xp = 0
	api.xpMax = 0
	api.fire("PLAYER_LOGOUT")
	local character = latest().character
	check(character.money == 12845, "logout keeps the last observed money")
	check(character.fromCache == true, "an overlaid logout character is marked as cached")
	check(type(character.cachedAt) == "string" and string.find(character.cachedAt, "^%d%d%d%d%-%d%d%-%d%dT") ~= nil,
		"a cached logout character says when its values were observed")
end

local function test_logout_cache_time_follows_the_reused_field()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.xp = 150
	api.fire("PLAYER_XP_UPDATE")
	-- Every observation reads XP as well as money, so this is the last live XP read.
	api.serverTime = api.serverTime + 900
	api.now = 900
	api.money = 12345 + 700
	api.fire("PLAYER_MONEY")
	local xpSeen = tel_role("checkpoint").xpAt
	-- At logout, a minute later, only XP reads zero. Money is live.
	api.serverTime = api.serverTime + 60
	api.xp = 0
	api.xpMax = 0
	api.fire("PLAYER_LOGOUT")
	local snap = latest()
	local character = snap.character
	check(character.xp == 150, "logout keeps the last observed XP")
	check(character.money == 12345 + 700, "money is the live logout value")
	check(character.fromCache == true, "a reused XP value marks the character as cached")
	check(character.cachedAt == xpSeen, "the cache time is the last live XP read")
	check(character.cachedAt < snap.capturedAt, "reused XP is not stamped with the logout instant")
end

H.register("capture", "logout_cached_character_values_carry_their_time", test_logout_cached_character_values_carry_their_time)
H.register("capture", "logout_cache_time_follows_the_reused_field", test_logout_cache_time_follows_the_reused_field)
end

H.register("capture", "refused_reload_does_not_swallow_the_logout_snapshot", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("")
	check(latest().trigger == "slash", "the slash snapshot is saved")
	local before = history_count()
	api.flush()
	api.fire("PLAYER_LOGOUT")
	check(latest().trigger == "logout", "a logout long after a refused reload saves a logout snapshot")
	check(history_count() == before + 1, "that logout appends one history row")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("")
	before = history_count()
	api.fire("PLAYER_LOGOUT")
	check(latest().trigger == "slash", "the logout that is the reload itself still saves nothing new")
	check(history_count() == before, "the reload does not append a history row")
end)

H.register("capture", "vendor_values_survive_a_cold_login", function()
	local function gear(cached)
		api.itemInfo[11111].vendorPrice = 2500
		api.itemInfo[11111].cached = cached
		api.itemInfo[1700].vendorPrice = 1200
		api.itemInfo[1700].cached = cached
	end
	local function live_bound()
		local view = HuckCapture.view
		if type(view) ~= "table" or type(view.wealthGroup) ~= "table" or type(view.wealthGroup.wealth) ~= "table" then
			return nil
		end
		return view.wealthGroup.wealth.equipment.boundValue
	end

	load_addon()
	api.install_auctionator()
	gear(true)
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	check(live_bound() == 3700, "with items loaded the live panel values soulbound gear at vendor price")
	api.fire("PLAYER_LOGOUT")
	check(latest().wealth.equipment.boundValue == 3700, "and so does the saved snapshot")
	local savedTotal = latest().wealth.total

	-- Next login: nothing is loaded yet, but the last saved prices are known.
	reload_addon()
	api.install_auctionator()
	gear(false)
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	check(live_bound() == 3700, "a cold login still values soulbound gear, from the last saved prices")
	check(HuckCapture.view.wealthGroup.wealth.total == savedTotal, "the live total matches the saved one")
	api.flush()
	api.slash("show")
	HuckOverview.Refresh()
	local model = HuckOverview.lastModel
	check(model.total == savedTotal, "the headline is the same net worth the last snapshot saved")
	check(
		model.netWorthChangeUnavailable == true or model.netWorthChange == 0,
		"and it reports no change this session when nothing changed"
	)
	gear(true)

	-- First ever login: no saved prices to fall back on. The panel asks again
	-- once the client has had time to load the items.
	load_addon()
	api.install_auctionator()
	gear(false)
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	check(live_bound() == 0, "with nothing loaded and nothing saved, soulbound gear has no value yet")
	gear(true)
	api.flush()
	check(live_bound() == 3700, "the panel quotes again once the items have loaded")
	local helm = find_price(HuckCapture.view.prices.data.items, 11111)
	check(helm ~= nil and helm.sellValue == 2500 and helm.sellValueState == "positive", "the new quote holds the vendor price")

	-- Items that never load: it gives up after a few tries.
	load_addon()
	api.install_auctionator()
	gear(false)
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.flush()
	api.flush()
	api.flush()
	check(HuckCapture._live.sellRetries == 3, "it asks again three times at most")
	gear(true)
end)

H.register("capture", "identity_secret_access_helpers_and_no_duplicates", function()
	load_addon()

	-- Normal accessible primitive values and tables
	check(HuckIdentity.IsSecret(42) == false, "plain number is not secret")
	check(HuckIdentity.CanAccess("abc") == true, "plain string is accessible")
	check(HuckIdentity.CanAccessTable({}) == true, "plain table is accessible")
	check(HuckIdentity.CanAccessTable("not-a-table") == false, "non-table fails CanAccessTable")
	check(HuckIdentity.StoreValue(42) == 42, "StoreValue keeps number")
	check(HuckIdentity.StoreValue(false) == false, "StoreValue keeps false boolean")
	check(HuckIdentity.StoreValue("Huck") == "Huck", "StoreValue keeps string")
	check(HuckIdentity.StoreValue(nil) == nil, "StoreValue drops nil")
	check(HuckIdentity.StoreValue({}) == nil, "StoreValue drops tables")
	check(HuckIdentity.StoreValue(function() end) == nil, "StoreValue drops functions")

	-- Mocked Blizzard secret-value and secret-table predicates (always restored)
	local savedIsSecret = _G.issecretvalue
	local savedCanAccess = _G.canaccessvalue
	local savedIsSecretTable = _G.issecrettable
	local savedCanAccessTable = _G.canaccesstable

	local secretSentinel = "SECRET"
	local opaqueSentinel = "INACCESSIBLE"
	local secretTbl = {}
	local opaqueTbl = {}

	_G.issecretvalue = function(v)
		return v == secretSentinel
	end
	_G.canaccessvalue = function(v)
		if v == opaqueSentinel then
			return false
		end
		return v ~= secretSentinel
	end
	_G.issecrettable = function(t)
		return t == secretTbl
	end
	_G.canaccesstable = function(t)
		return t ~= opaqueTbl and t ~= secretTbl
	end

	check(HuckIdentity.IsSecret(secretSentinel) == true, "IsSecret honours issecretvalue")
	check(HuckIdentity.CanAccess(secretSentinel) == false, "CanAccess rejects secret value")
	check(HuckIdentity.CanAccess(opaqueSentinel) == false, "CanAccess honours canaccessvalue=false")
	check(HuckIdentity.StoreValue(secretSentinel) == nil, "StoreValue drops secret value")
	check(HuckIdentity.StoreValue(opaqueSentinel) == nil, "StoreValue drops inaccessible value")
	check(HuckIdentity.StoreValue("ok") == "ok", "StoreValue still stores accessible string")
	check(HuckIdentity.CanAccessTable(secretTbl) == false, "CanAccessTable rejects secret table")
	check(HuckIdentity.CanAccessTable(opaqueTbl) == false, "CanAccessTable rejects inaccessible table")
	check(HuckIdentity.CanAccessTable({}) == true, "CanAccessTable allows accessible table")

	_G.issecretvalue = savedIsSecret
	_G.canaccessvalue = savedCanAccess
	_G.issecrettable = savedIsSecretTable
	_G.canaccesstable = savedCanAccessTable

	-- Verify no TOC file other than Identity.lua defines duplicate secret/access helpers
	local files = toc_lua_files(root .. "/Huck/Huck.toc")
	local patterns = {
		"local%s+function%s+IsSecret%s*%(",
		"local%s+function%s+CanAccess%s*%(",
		"local%s+function%s+CanAccessTable%s*%(",
		"local%s+function%s+StoreValue%s*%(",
	}
	local fi = 1
	while fi <= #files do
		local rel = files[fi]
		if rel ~= "Identity.lua" then
			local src = read_file(root .. "/Huck/" .. rel)
			local pi = 1
			while pi <= #patterns do
				check(
					string.match(src, patterns[pi]) == nil,
					rel .. " does not declare duplicate local secret/access helper"
				)
				pi = pi + 1
			end
		end
		fi = fi + 1
	end
end)
end
