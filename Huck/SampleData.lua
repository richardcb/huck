local SampleData = {}

local DAY = 86400
local SESSION_ID = "demo-s1"
local TOKEN = "Forever-Elandria"

local function SafeCall(fn, ...)
	if type(fn) ~= "function" then
		return
	end
	local packed = { pcall(fn, ...) }
	if not packed[1] then
		return
	end
	return packed[2]
end

local function Copper(gold, silver, copper)
	return gold * 10000 + silver * 100 + (copper or 0)
end

local function Stamp(serverTime)
	if type(serverTime) ~= "number" then
		return nil
	end
	if type(date) == "function" then
		local text = HuckIdentity.StoreValue(SafeCall(date, "!%Y-%m-%dT%H:%M:%SZ", serverTime))
		if type(text) == "string" then
			return text
		end
	end
	return string.format("2026-11-14T%02d:%02d:%02dZ", math.floor(serverTime / 3600) % 24, math.floor(serverTime / 60) % 60, serverTime % 60)
end

local function Link(itemId, name)
	return "|Hitem:" .. tostring(itemId) .. "::::::::|h[" .. name .. "]|h|r"
end

local function Merge(row, extra)
	if type(extra) ~= "table" then
		return row
	end
	for key, value in pairs(extra) do
		row[key] = value
	end
	return row
end

local function Item(itemId, name, count, quality, extra)
	return Merge({
		itemId = itemId,
		name = name,
		count = count,
		quality = quality,
		bound = false,
		link = Link(itemId, name),
		ready = true,
	}, extra)
end

local function Price(itemId, unitPrice, vendorPrice, age)
	local row = { itemId = itemId }
	if type(unitPrice) == "number" then
		row.unitPrice = unitPrice
	end
	if type(vendorPrice) == "number" then
		row.vendorPrice = vendorPrice
	end
	if type(age) == "number" then
		row.age = age
	end
	return row
end

local function Recipes(profession, professionId, count)
	local items = {}
	local i = 1
	while i <= count do
		items[i] = {
			recipeId = professionId * 1000 + i,
			spellId = professionId * 1000 + i,
			name = profession .. " Recipe " .. tostring(i),
			profession = profession,
			professionId = professionId,
		}
		i = i + 1
	end
	return items
end

local function AppendAll(dst, src)
	local i = 1
	while i <= #src do
		dst[#dst + 1] = src[i]
		i = i + 1
	end
end

local function Point(sessionId, observedAt, netWorth, gold, extra)
	local row = {
		sessionId = sessionId,
		observedAt = observedAt,
		netWorthCopper = netWorth,
		moneyCopper = gold,
		generation = 1,
		sequence = 1,
	}
	return Merge(row, extra)
end

local function Lerp(a, b, frac)
	return math.floor(a + (b - a) * frac + 0.5)
end

local function Series(sessionId, startTime, startNet, startGold, endNet, endGold, minutes, stepMin)
	local rows = {}
	local steps = math.floor(minutes / stepMin)
	if steps < 1 then
		steps = 1
	end
	local i = 0
	while i <= steps do
		local frac = i / steps
		rows[#rows + 1] = Point(
			sessionId,
			Stamp(startTime + i * stepMin * 60),
			Lerp(startNet, endNet, frac),
			Lerp(startGold, endGold, frac),
			{ sessionSeconds = i * stepMin * 60, sequence = i + 1 }
		)
		i = i + 1
	end
	return rows
end

local function LedgerRow(sequence, sessionId, observedAt, copper, source, confidence, kinds, extra)
	local row = {
		sequence = sequence,
		generation = 1,
		sessionId = sessionId,
		observedAt = observedAt,
		copper = copper,
		source = source,
		confidence = confidence,
		evidenceKinds = kinds,
		role = "ledger",
	}
	return Merge(row, extra)
end

local function Faction(name, reaction, standing, minV, maxV, label)
	return {
		name = name,
		reaction = reaction,
		standing = standing,
		min = minV,
		max = maxV,
		standingLabel = label,
		isHeader = false,
	}
end

local function Quest(title, have, need, text, complete)
	local objectives
	if type(need) == "number" then
		objectives = {
			{ have = have, need = need, text = text, finished = complete == true },
		}
	end
	return {
		title = title,
		isComplete = complete == true,
		objectives = objectives,
	}
end

function SampleData.Build()
	local now = HuckIdentity.StoreValue(SafeCall(GetServerTime))
	if type(now) ~= "number" then
		now = 1763160000
	end
	local sessionSeconds = 2 * 3600 + 14 * 60
	local gold = Copper(1964, 22, 0)
	local bagsValue = Copper(1138, 5, 0)
	local bankValue = Copper(1402, 60, 0)
	local gearValue = Copper(307, 49, 0)
	local itemsValue = bagsValue + bankValue + gearValue
	local total = Copper(4812, 37, 5)
	local netWorthDelta = Copper(212, 40, 0)
	local startTotal = total - netWorthDelta
	local character = {
		name = "Elandria",
		realm = "Forever",
		normalizedRealm = "Forever",
		level = 58,
		className = "Mage",
		money = gold,
	}
	local sessionCharacter = {
		kind = "realm-name",
		token = TOKEN,
	}
	local enchanting = Recipes("Enchanting", 333, 182)
	local tailoring = Recipes("Tailoring", 197, 96)
	local recipeItems = {}
	AppendAll(recipeItems, enchanting)
	AppendAll(recipeItems, tailoring)
	local bags = {
		items = {
			Item(13468, "Black Lotus", 4, 1),
			Item(16203, "Greater Eternal Essence", 9, 2),
			Item(13452, "Elixir of the Mongoose", 10, 1),
			Item(14342, "Mooncloth", 3, 2),
			Item(12811, "Righteous Orb", 6, 2),
			Item(9874, "Councillor's Cloak of Intellect", 1, 2, {
				itemLevel = 54,
				classID = 4,
				requiredSkill = 175,
				bound = false,
			}),
			Item(13863, "Runecloth Gloves", 1, 2, {
				itemLevel = 52,
				classID = 4,
				requiredSkill = 175,
			}),
			Item(12408, "Thorium Bracers", 1, 2, {
				itemLevel = 51,
				classID = 4,
				requiredSkill = 175,
				bound = true,
			}),
			Item(13858, "Runecloth Robe", 1, 2, {
				itemLevel = 52,
				classID = 4,
				requiredSkill = 175,
			}),
			Item(16716, "Wildheart Belt", 1, 2, {
				itemLevel = 54,
				classID = 4,
				requiredSkill = 175,
			}),
			Item(2121, "Tattered Cloth", 14, 0, { classID = 4, itemLevel = 5 }),
			Item(17056, "Light Feather", 20, 1),
			Item(6342, "Formula: Enchant Bracer", 1, 2, { classID = 9, itemLevel = 20 }),
		},
	}
	local bank = {
		fromCache = true,
		cachedServerTime = now - (2 * DAY + 3 * 3600),
		items = {
			Item(12360, "Arcanite Bar", 12, 2),
			Item(14344, "Large Brilliant Shard", 18, 3),
			Item(14047, "Runecloth", 160, 1),
			Item(14256, "Felcloth", 14, 2),
			Item(12808, "Essence of Undeath", 12, 1),
			Item(20520, "Dark Rune", 3, 2),
			Item(12359, "Thorium Bar", 20, 1),
			Item(7910, "Star Ruby", 2, 2),
			Item(6037, "Truesilver Bar", 7, 1),
			Item(11608, "Dark Iron Pulverizer", 1, 3, {
				itemLevel = 55,
				classID = 2,
				requiredSkill = 225,
			}),
		},
	}
	local equipment = {
		Item(11111, "Test Helm", 1, 2, { bound = true, itemLevel = 50, classID = 4 }),
	}
	local prices = {
		cachedServerTime = now - 14 * 3600,
		items = {
			Price(12360, Copper(38, 50, 0), 2000, 8),
			Price(13468, Copper(61, 20, 0), 1000, 1),
			Price(14344, Copper(9, 85, 0), 500, 1),
			Price(14047, 4200, 100, 1),
			Price(16203, Copper(6, 40, 0), 300, 9),
			Price(13452, Copper(3, 75, 0), 150, 2),
			Price(14342, Copper(11, 0, 0), 400, 3),
			Price(14256, Copper(1, 90, 0), 80, 1),
			Price(12811, nil, 800, 1),
			Price(20520, nil, nil, 0),
			Price(12359, nil, 250, 1),
			Price(7910, Copper(4, 0, 0), 200, 12),
			Price(6037, Copper(1, 50, 0), 125),
			Price(9874, Copper(6, 12, 0), 241, 1),
			Price(13863, Copper(4, 20, 0), 200, 1),
			Price(13858, Copper(3, 10, 0), 152, 1),
			Price(16716, nil, 148, 2),
			Price(2121, nil, 200, 1),
			Price(17056, nil, 50, 1),
			Price(11608, Copper(38, 0, 0), 412, 1),
		},
	}
	local skills = {
		{ name = "Enchanting", skillId = 333, rank = 300, maxRank = 300 },
		{ name = "Tailoring", skillId = 197, rank = 285, maxRank = 300 },
		{ name = "First Aid", skillId = 129, rank = 300, maxRank = 300 },
		{ name = "Cooking", skillId = 185, rank = 225, maxRank = 300 },
		{ name = "Fishing", skillId = 356, rank = 1, maxRank = 300 },
	}
	local recipes = {
		scanned = true,
		cachedServerTime = now - 2 * DAY,
		items = recipeItems,
		scans = {
			{ profession = "Enchanting", professionId = 333, cachedServerTime = now - 2 * DAY, recipeCount = 182 },
			{ profession = "Tailoring", professionId = 197, cachedServerTime = now - 6 * DAY, recipeCount = 96 },
			{ profession = "First Aid", professionId = 129, cachedServerTime = now - 2 * DAY, recipeCount = 0 },
			{ profession = "Cooking", professionId = 185, cachedServerTime = now - 9 * DAY, recipeCount = 0 },
		},
	}
	local reputations = {
		Faction("Argent Dawn", 7, 8400, 0, 21000, "Revered"),
		Faction("Timbermaw Hold", 6, 6250, 0, 12000, "Honored"),
		Faction("Thorium Brotherhood", 5, 2100, 0, 6000, "Friendly"),
		Faction("Zandalar Tribe", 4, 1800, 0, 3000, "Neutral"),
		Faction("Darnassus", 8, 999, 0, 1000, "Exalted"),
		Faction("Cenarion Circle", 5, 4410, 0, 6000, "Friendly"),
	}
	local quests = {
		Quest("Morrowgrain Research", 7, 10, "Morrowgrain", false),
		Quest("Deadwood of the North", 11, 15, "Deadwood Pathfinder slain", false),
		Quest("Cap of the Scarlet Savant", 0, 1, "Cap of the Scarlet Savant", false),
		{ title = "Words of the High Chief" },
		Quest("Glyphed Oaken Branch", 1, 1, "Glyphed Oaken Branch", true),
		Quest("The Super Egg-O-Matic", 3, 8, "Uncracked Scarab Shell", false),
		Quest("A Donation of Runecloth", 0, 60, "Runecloth", false),
	}
	local session = {
		sessionId = SESSION_ID,
		sessionSeconds = sessionSeconds,
		netCashCopper = Copper(186, 12, 0),
		goldPerHourCopper = Copper(83, 34, 0),
		xpPerHour = 41200,
		xpGained = 92140,
		level = 58,
		xp = 92300,
		xpMax = 130000,
		xpMeaningful = true,
		coverageSufficient = true,
		cashBaselineValid = true,
		moneyCopper = gold,
		cached = false,
		character = sessionCharacter,
		close = "open",
	}
	local ledgerRecords = {
		LedgerRow(1, SESSION_ID, Stamp(now - 14 * 60), Copper(1, 14, 0), "loot", "high", { "chat_money" }),
		LedgerRow(2, SESSION_ID, Stamp(now - 18 * 60), -Copper(4, 10, 0), "repair", "high", { "repair_cost", "merchant_open" }),
		LedgerRow(3, SESSION_ID, Stamp(now - 36 * 60), Copper(62, 0, 0), "auction", "medium", { "auction_invoice" }),
		LedgerRow(4, SESSION_ID, Stamp(now - 51 * 60), -Copper(55, 0, 0), "unknown", "unknown", { "player_money" }, { gap = true }),
		LedgerRow(5, SESSION_ID, Stamp(now - 65 * 60), Copper(12, 40, 0), "vendor_sale", "high", { "merchant_open" }),
		LedgerRow(6, SESSION_ID, Stamp(now - 83 * 60), Copper(9, 50, 0), "quest", "high", { "quest_turned_in" }),
		LedgerRow(7, SESSION_ID, Stamp(now - 90 * 60), Copper(135, 55, 0), "auction", "medium", { "auction_invoice" }),
		LedgerRow(8, SESSION_ID, Stamp(now - 100 * 60), Copper(29, 25, 0), "quest", "high", { "quest_complete" }),
		LedgerRow(9, SESSION_ID, Stamp(now - 110 * 60), Copper(22, 14, 0), "loot", "high", { "chat_money" }),
		LedgerRow(10, SESSION_ID, Stamp(now - 118 * 60), Copper(14, 70, 0), "transfer_refund", "medium", { "mail_inbox" }),
		LedgerRow(11, SESSION_ID, Stamp(now - 125 * 60), -Copper(14, 32, 0), "repair", "high", { "repair_cost" }),
		LedgerRow(12, SESSION_ID, Stamp(now - 130 * 60), -Copper(26, 0, 0), "purchase", "high", { "merchant_open" }),
	}
	local retainedExtra = {
		LedgerRow(20, "demo-s0", Stamp(now - DAY), Copper(40, 0, 0), "quest", "high", { "quest_turned_in" }),
		LedgerRow(21, "demo-s0", Stamp(now - DAY - 600), -Copper(12, 0, 0), "vendor_sale", "high", { "merchant_open" }),
	}
	local i = 1
	while i <= #retainedExtra do
		retainedExtra[i].character = { token = TOKEN }
		i = i + 1
	end
	local friStart = 1794592800
	local satStart = 1794647400
	local nowStart = 1794684360
	local samples = {}
	AppendAll(samples, Series("demo-fri", friStart, Copper(4100, 0, 0), Copper(1500, 0, 0), Copper(4240, 40, 0), Copper(1580, 0, 0), 240, 10))
	AppendAll(samples, Series("demo-sat", satStart, Copper(4300, 0, 0), Copper(1620, 0, 0), Copper(4460, 0, 0), Copper(1740, 0, 0), 410, 10))
	AppendAll(samples, Series(SESSION_ID, nowStart, startTotal, Copper(1778, 0, 0), total, gold, math.floor(sessionSeconds / 60), 10))
	local summaries = {}
	local s = 1
	while s <= 29 do
		summaries[s] = {
			sessionId = "demo-old-" .. tostring(s),
			sessionSeconds = 3600,
			netCashCopper = 1000 * s,
		}
		s = s + 1
	end
	local snapshot = {
		schemaVersion = 1,
		addon = "Huck",
		addonVersion = "1.0.0",
		serverTime = now,
		capturedAt = Stamp(now),
		trigger = "demo",
		character = character,
		client = { forever = true },
		bags = bags,
		bank = bank,
		equipment = equipment,
		prices = prices,
		skills = skills,
		recipes = recipes,
		reputations = reputations,
		quests = quests,
		completedQuests = { count = 1284, ids = { 1, 2, 3 }, truncated = false },
		wealth = {
			gold = gold,
			itemsValue = itemsValue,
			boundValue = Copper(1026, 18, 0),
			total = total,
			priced = 41,
			unpriced = 6,
			bags = { value = bagsValue, boundValue = 0, unpriced = 2 },
			bank = { value = bankValue, boundValue = 0, unpriced = 3, fromCache = true },
			equipment = { value = gearValue, boundValue = Copper(307, 49, 0), unpriced = 1 },
		},
		priceCoverage = {
			providerPresent = true,
			priced = 41,
			unpriced = 6,
			stale = 4,
		},
		ledger = {
			schemaVersion = 1,
			observedDeltaCopper = Copper(186, 12, 0),
			attributedCopper = Copper(241, 12, 0),
			unknownCopper = -Copper(55, 0, 0),
			complete = true,
			truncated = false,
			gap = false,
			records = ledgerRecords,
		},
		session = session,
	}
	local startSnapshot = {
		session = {
			sessionId = SESSION_ID,
			character = sessionCharacter,
		},
		wealth = {
			gold = Copper(1778, 0, 0),
			total = startTotal,
		},
	}
	return {
		character = character,
		snapshot = snapshot,
		session = session,
		sessionId = SESSION_ID,
		sessionCount = 30,
		history = { startSnapshot },
		ledger = snapshot.ledger,
		telemetryLedger = retainedExtra,
		chart = {
			samples = samples,
			summaries = summaries,
			active = session,
			longRange = samples,
			retainedCount = #samples,
		},
	}
end

HuckSampleData = SampleData
