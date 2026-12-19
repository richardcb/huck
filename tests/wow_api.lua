local api = {
	now = 0,
	messages = {},
	registered = {},
	registerAttempts = {},
	unknownEvents = {},
	OnEvent = nil,
}

local queue = {}

local function player_only(unit)
	if unit ~= "player" then
		error("unit is not player: " .. tostring(unit))
	end
end

local timer = {}

function timer.After(seconds, fn)
	queue[#queue + 1] = { at = api.now + seconds, fn = fn }
end

function timer.NewTicker(seconds, fn, iterations)
	local state = { cancelled = false, count = 0 }
	local function tick()
		if state.cancelled then
			return
		end
		fn()
		state.count = state.count + 1
		if iterations ~= nil and state.count >= iterations then
			return
		end
		queue[#queue + 1] = { at = api.now + seconds, fn = tick }
	end
	queue[#queue + 1] = { at = api.now + seconds, fn = tick }
	return {
		Cancel = function()
			state.cancelled = true
		end,
	}
end

local function soonest()
	local best = 1
	local i = 2
	while i <= #queue do
		if queue[i].at < queue[best].at then
			best = i
		end
		i = i + 1
	end
	return best
end

function api.step()
	if #queue == 0 then
		return false
	end
	local item = table.remove(queue, soonest())
	api.now = item.at
	item.fn()
	return true
end

function api.flush()
	local guard = 0
	while #queue > 0 do
		guard = guard + 1
		if guard > 50 then
			error("timer queue did not drain")
		end
		api.step()
	end
end

function api.fire(event, ...)
	local frames = api.frames or {}
	local dispatched = false
	local anyHandler = false
	local i = 1
	while i <= #frames do
		local frame = frames[i]
		if frame.scripts and type(frame.scripts.OnEvent) == "function" then
			anyHandler = true
		end
		if frame.events and frame.events[event] == true then
			local handler = frame.scripts and frame.scripts.OnEvent
			if type(handler) == "function" then
				handler(frame, event, ...)
				dispatched = true
			end
		end
		i = i + 1
	end
	if not anyHandler then
		error("OnEvent was not captured")
	end
	return dispatched
end

function api.slash(msg)
	if type(SlashCmdList) ~= "table" or type(SlashCmdList.HUCK) ~= "function" then
		error("slash command was not registered")
	end
	SlashCmdList.HUCK(msg or "")
end

function api.reset()
	while #queue > 0 do
		table.remove(queue)
	end
	api.now = 0
	api.messages = {}
	api.registered = {}
	api.registerAttempts = {}
	api.unknownEvents = {}
	C_EventUtils = nil
	api.OnEvent = nil
	api.frames = {}
	api.secretTables = {}
	api.deniedTables = {}
	api.ignoreScrollChild = false
	api.guid = "Player-1-00000001"
	api.serverTime = 1700000000
	api.utcOffsetSeconds = 0
	api.name = "Richard"
	api.unitRealm = "Everlook"
	api.realm = "Everlook"
	api.normalizedRealm = "Everlook"
	api.level = 22
	api.xp = 100
	api.xpMax = 20000
	api.rested = 50
	api.money = 12345
	api.zone = "Stormwind City"
	api.subzone = "Trade District"
	api.inInstance = false
	api.instanceType = "none"
	api.mapId = 84
	api.mapName = "Stormwind City"
	api.x = 0.4
	api.y = 0.6
	api.pvp = true
	api.inCombat = false
	api.target = nil
	api.superTrackedQuestID = nil
	api.questWatches = {}
	api.canViewBank = false
	api.numPurchasedTabs = 1
	api.purchasedTabIDsThrow = false
	api.purchasedTabCountThrow = false
	api.containerNumSlotsThrow = {}
	api.containerItemInfoThrow = {}
	api.secrets = {}
	api.inbox = {}
	api.repairCost = 0
	api.canRepair = false
	api.buyback = {}
	api.questRewardMoney = 0
	api.questLogRewardMoney = 0
	api.on_money = nil
	api.reloadHooks = {}
	api.parentSets = {}
	api.attributeSets = {}
	api.hookScripts = {}
	api.reloadCount = 0
	api.screenshotCount = 0
	api.screenshots = {}
	api.screenshotResult = "succeed"
	api.cvars = {
		screenshotFormat = "jpeg",
		screenshotQuality = "3",
	}
	api.screenWidth = 1920
	api.screenHeight = 1080
	api.physicalWidth = 3840
	api.physicalHeight = 1080
	api.containerEnumerate = true
	api.inventoryFail = false
	api.auctionatorListeners = {}
	api.auctionDepositCalls = 0
	ForeverLevelingBiS_API = nil
	ItemTreeAPI = nil
	Journalator = nil
	GetAuctionDeposit = nil
	CreateColor = nil
	api.itemInfo = {
		[2589] = {
			name = "Linen Cloth",
			quality = 1,
			itemLevel = 5,
			classID = 7,
			subclassID = 5,
			className = "Trade Goods",
			subClassName = "Cloth",
			stackCount = 20,
			bindType = 0,
			cached = true,
			texture = "Interface\\Icons\\INV_Fabric_Linen_01",
		},
		[6948] = {
			name = "Hearthstone",
			quality = 1,
			itemLevel = 1,
			classID = 15,
			subclassID = 0,
			className = "Miscellaneous",
			subClassName = "Junk",
			bindType = 1,
			cached = true,
		},
		[11111] = {
			name = "Test Helm",
			quality = 2,
			itemLevel = 20,
			minLevel = 15,
			classID = 4,
			subclassID = 1,
			className = "Armor",
			subClassName = "Cloth",
			equipLoc = "INVTYPE_HEAD",
			bindType = 1,
			cached = true,
		},
		[1700] = {
			name = "Test Weapon",
			quality = 3,
			itemLevel = 25,
			minLevel = 20,
			classID = 2,
			subclassID = 7,
			className = "Weapon",
			subClassName = "Sword",
			equipLoc = "INVTYPE_WEAPONMAINHAND",
			bindType = 1,
			cached = true,
		},
		[6218] = {
			name = "Runed Copper Rod",
			quality = 1,
			itemLevel = 5,
			classID = 7,
			subclassID = 12,
			cached = true,
		},
		[6217] = {
			name = "Copper Rod",
			quality = 1,
			itemLevel = 5,
			classID = 7,
			subclassID = 12,
			cached = true,
		},
		[10940] = {
			name = "Strange Dust",
			quality = 1,
			itemLevel = 10,
			classID = 7,
			subclassID = 12,
			cached = true,
		},
	}
	api.itemLoads = {}
	api.knownSpells = {}
	api.spellCasts = {}
	api.importString = string.rep("I", 400)
	api.specGroup = 1
	api.combatConfigID = 4242
	api.activeConfigID = 4242
	api.inventory = {
		[1] = "item:11111",
		[16] = "item:1700",
	}
	api.inventoryBound = {
		[1] = true,
		[16] = true,
	}
	api.activeImport = "CLASS-TALENTS"
	api.purchasedTabIDs = { 6 }
	api.numSlots = { [0] = 4, [6] = 4 }
	api.container = {
		[0] = {
			[1] = {
				itemID = 2589,
				stackCount = 20,
				quality = 1,
				hyperlink = "item:2589",
				isBound = false,
			},
		},
		[6] = {
			[1] = {
				itemID = 6948,
				stackCount = 1,
				quality = 1,
				hyperlink = "item:6948",
				isBound = true,
			},
		},
	}
	api.skills = {
		{ isHeader = true, name = "Professions" },
		{
			isHeader = false,
			skillID = 633,
			name = "Lockpicking",
			rank = 1,
			maxRank = 1,
			modifier = 0,
			tempPoints = 0,
			skillLineCategoryID = 6,
			parentSkillLineID = 0,
		},
	}
	api.quests = {
		{ isHeader = true, title = "Class" },
		{
			isHeader = false,
			questLogIndex = 2,
			questID = 500,
			title = "The First Quest",
			level = 2,
			difficultyLevel = 1,
		},
	}
	api.objectives = {
		[500] = {
			{
				text = "Pick a pocket",
				type = "monster",
				numFulfilled = 1,
				numRequired = 1,
				finished = true,
			},
		},
	}
	api.questComplete = { [500] = true }
	api.questFailed = { [500] = false }
	api.completedQuestIDs = { 6, 7, 8 }
	api.specIndex = 2
	api.specId = 260
	api.specName = "Combat"
	api.spellNames = { [1752] = "Sinister Strike" }
	api.tradeSkillReady = false
	api.tradeSkillLine = nil
	api.npcCrafting = false
	api.tradeSkillLinked = false
	api.tradeSkillGuild = false
	api.profession = {
		professionName = "Enchanting",
		professionID = 333,
		isPrimaryProfession = true,
	}
	api.recipes = {
		{
			recipeID = 7418,
			name = "Enchant Bracer - Minor Health",
			learned = true,
		},
		{
			recipeID = 9999,
			name = "Not Learned",
			learned = false,
		},
		{
			recipeID = 7421,
			name = "Runed Copper Rod",
			learned = true,
		},
	}
	api.classicTradeSkills = {}
	api.crafts = {}
	api.craftSkillLine = nil
	api.factions = {
		{
			isHeader = true,
			isHeaderWithRep = false,
			isCollapsed = true,
			factionID = 469,
			name = "Alliance",
			reaction = 1,
			currentStanding = 0,
			currentReactionThreshold = 0,
			nextReactionThreshold = 0,
		},
		{
			isHeader = false,
			isHeaderWithRep = false,
			isCollapsed = false,
			isChild = true,
			parent = 469,
			factionID = 47,
			name = "Ironforge",
			reaction = 5,
			currentStanding = 3100,
			currentReactionThreshold = 3000,
			nextReactionThreshold = 9000,
		},
		{ isHeader = true, isHeaderWithRep = false, isCollapsed = false, name = "Ignore", factionID = 1 },
		{
			isHeader = true,
			isHeaderWithRep = true,
			isCollapsed = false,
			factionID = 5,
			name = "City",
			reaction = 4,
			currentStanding = 100,
			currentReactionThreshold = 0,
			nextReactionThreshold = 3000,
		},
		{
			isHeader = false,
			isHeaderWithRep = false,
			isCollapsed = false,
			isChild = true,
			parent = 5,
			factionID = 72,
			name = "Stormwind",
			reaction = 5,
			currentStanding = 3000,
			currentReactionThreshold = 3000,
			nextReactionThreshold = 9000,
		},
	}
	api.nodes = {
		[1001] = {
			ID = 1001,
			ranksPurchased = 0,
			activeRank = 0,
			currentRank = 0,
			maxRanks = 1,
			entryIDs = { 901 },
		},
		[1002] = {
			ID = 1002,
			ranksPurchased = 2,
			activeRank = 2,
			currentRank = 2,
			maxRanks = 3,
			activeEntry = { entryID = 900 },
			entryIDs = { 900 },
		},
	}
	api.projectId = 18
	api.camelot = 18

	C_Timer = timer
	SLASH_HUCK1 = nil
	SLASH_HUCK2 = nil
	SLASH_OTHER1 = nil
	SlashCmdList = {}
	Auctionator = nil
	WOW_PROJECT_ID = api.projectId
	WOW_PROJECT_CAMELOT = api.camelot
	INVSLOT_FIRST_EQUIPPED = 1
	INVSLOT_LAST_EQUIPPED = 19

	Enum = {
		BagIndex = {
			Backpack = 0,
			Bag_1 = 1,
			Bag_2 = 2,
			Bag_3 = 3,
			Bag_4 = 4,
			ReagentBag = 5,
			CharacterBankTab_1 = 6,
		},
		BankType = { Character = 1 },
		GameRule = { PvPRuleset = 10, RPRuleset = 11, HardcoreRuleset = 12 },
		TooltipDataType = { Item = 0 },
	}

	api.tooltipPostCalls = {}
	TooltipDataProcessor = {
		calls = {},
		AddTooltipPostCall = function(dataType, fn)
			TooltipDataProcessor.calls[#TooltipDataProcessor.calls + 1] = {
				dataType = dataType,
				fn = fn,
			}
		end,
	}
	TooltipUtil = {
		GetDisplayedItem = function(tooltip)
			if type(tooltip) ~= "table" then
				return nil
			end
			return tooltip.displayedName, tooltip.displayedLink
		end,
	}
	api.shoppingLists = {}
	api.shoppingListGetError = nil
	api.shoppingListCreateError = nil
	api.auctionatorCalls = {
		create = {},
		convert = {},
		get = {},
		search = 0,
		scan = 0,
		sellSlot = 0,
	}

	FACTION_STANDING_LABEL1 = "Hated"
	FACTION_STANDING_LABEL2 = "Hostile"
	FACTION_STANDING_LABEL3 = "Unfriendly"
	FACTION_STANDING_LABEL4 = "Neutral"
	FACTION_STANDING_LABEL5 = "Friendly"
	FACTION_STANDING_LABEL6 = "Honored"
	FACTION_STANDING_LABEL7 = "Revered"
	FACTION_STANDING_LABEL8 = "Exalted"
	GetQuestsCompleted = nil
	api.auctionPrices = {
		[2589] = 1234,
		[11111] = 50000,
		[1700] = 8000,
		[6218] = 200,
		[6217] = 50,
		[10940] = 80,
	}
	api.auctionAges = {
		[2589] = 0,
		[11111] = 2,
		[1700] = 1,
		[6218] = 3,
		[6217] = 0,
		[10940] = 1,
	}
	api.vendorPrices = {
		[2589] = 13,
		[6948] = 0,
		[11111] = 100,
		[1700] = 50,
		[6218] = 40,
		[6217] = 5,
	}
	api.recipeSchematics = {
		[7418] = {
			reagentSlotSchematics = {
				{ reagents = { { itemID = 10940 } } },
			},
		},
		[7421] = {
			outputItemID = 6218,
			reagentSlotSchematics = {
				{ reagents = { { itemID = 6217 } } },
			},
		},
	}
	if type(C_SkillInfo) ~= "table" then
		C_SkillInfo = {}
	end
	function C_SkillInfo.GetNumSkillLines()
		return #api.skills
	end
	function C_SkillInfo.GetSkillLineInfo(index)
		return api.skills[index]
	end
	api.bind_snapshot_apis()
	api.bind_item_apis()
	api.bind_container_apis()
	UIParent = CreateFrame("Frame", "UIParent")
	Minimap = CreateFrame("Frame", "Minimap", UIParent)
	Minimap:SetSize(140, 140)
	MinimapCluster = CreateFrame("Frame", "MinimapCluster", UIParent)
	GameTooltip = CreateFrame("GameTooltip", "GameTooltip", UIParent)
	ItemRefTooltip = CreateFrame("GameTooltip", "ItemRefTooltip", UIParent)
	ShoppingTooltip1 = CreateFrame("GameTooltip", "ShoppingTooltip1", UIParent)
	MerchantFrame = CreateFrame("Frame", "MerchantFrame", UIParent)
	MerchantFrame:Hide()
	BankFrame = CreateFrame("Frame", "BankFrame", UIParent)
	BankFrame:Hide()
	AuctionHouseFrame = CreateFrame("Frame", "AuctionHouseFrame", UIParent)
	AuctionHouseFrame:Hide()
	ContainerFrameCombinedBags = CreateFrame("Frame", "ContainerFrameCombinedBags", UIParent)
	ContainerFrameCombinedBags.Items = {}
	function ContainerFrameCombinedBags:UpdateItems()
		self.updateCount = (self.updateCount or 0) + 1
	end
	GameFontNormal = "GameFontNormal"
	GameFontNormalSmall = "GameFontNormalSmall"
	function GetCoinTextureString(amount)
		local n = tonumber(amount) or 0
		if n < 0 then
			n = 0
		end
		n = math.floor(n)
		local gold = math.floor(n / 10000)
		local silver = math.floor((n % 10000) / 100)
		local copper = n % 100
		local parts = {}
		if gold > 0 then
			parts[#parts + 1] = tostring(gold) .. "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
		end
		if silver > 0 or gold > 0 then
			parts[#parts + 1] = tostring(silver) .. "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"
		end
		parts[#parts + 1] = tostring(copper) .. "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"
		return table.concat(parts, " ")
	end
	AddonCompartmentFrame = nil
	UISpecialFrames = {}
	LibStub = nil
	api.cursorX = 0
	api.cursorY = 0
end

local function faction_is_visible(rows, index)
	local row = rows[index]
	if type(row) ~= "table" then
		return false
	end
	if row.parent == nil then
		return true
	end
	local p = 1
	while p <= #rows do
		if rows[p].factionID == row.parent then
			if rows[p].isCollapsed then
				return false
			end
			return faction_is_visible(rows, p)
		end
		p = p + 1
	end
	return true
end

function api.visible_factions()
	local visible = {}
	local i = 1
	while i <= #api.factions do
		if faction_is_visible(api.factions, i) then
			visible[#visible + 1] = api.factions[i]
		end
		i = i + 1
	end
	return visible
end

function hooksecurefunc(arg1, arg2, arg3)
	if type(arg1) == "table" and type(arg2) == "string" and type(arg3) == "function" then
		local original = arg1[arg2]
		if type(original) ~= "function" then
			return
		end
		arg1[arg2] = function(...)
			original(...)
			arg3(...)
		end
		return
	end
	local name, fn = arg1, arg2
	if name == "ReloadUI" and type(fn) == "function" then
		api.reloadHooks = api.reloadHooks or {}
		api.reloadHooks[#api.reloadHooks + 1] = fn
		return
	end
	if type(name) == "string" and type(fn) == "function" then
		local original = _G[name]
		if type(original) ~= "function" then
			return
		end
		_G[name] = function(...)
			original(...)
			fn(...)
		end
	end
end

function GetCVar(name)
	if type(api.cvars) ~= "table" then
		return nil
	end
	return api.cvars[name]
end

function SetCVar(name, value)
	if type(api.cvars) ~= "table" then
		api.cvars = {}
	end
	api.cvars[name] = tostring(value)
end

function GetScreenWidth()
	return api.screenWidth or 1920
end

function GetScreenHeight()
	return api.screenHeight or 1080
end

function GetPhysicalScreenSize()
	return api.physicalWidth or 3840, api.physicalHeight or 1080
end

function Screenshot()
	api.screenshotCount = (api.screenshotCount or 0) + 1
	api.screenshots = api.screenshots or {}
	api.screenshots[#api.screenshots + 1] = { at = api.now }
	local result = api.screenshotResult
	if result == "none" then
		return
	end
	local event = "SCREENSHOT_SUCCEEDED"
	if result == "fail" then
		event = "SCREENSHOT_FAILED"
	end
	timer.After(0, function()
		api.fire(event)
	end)
end

function ReloadUI()
	api.reloadCount = (api.reloadCount or 0) + 1
	local hooks = api.reloadHooks or {}
	local i = 1
	while i <= #hooks do
		hooks[i]()
		i = i + 1
	end
end

-- ---------------------------------------------------------------------------
-- Geometry. Anchors resolve to screen rectangles and text has a width, so layout
-- tests can see overlap, overflow and clipping. Character widths are the client's
-- own, measured by /huck selfcheck fonts (docs/client-facts.md).
-- ---------------------------------------------------------------------------
api.geom = {}
api.screenWidth = 1365
api.screenHeight = 768

-- Width of each printable ASCII character (32 to 126) at size 12, in the client.
api.geom.FONT_PROBE_SIZE = 12
api.geom.FONT_FIRST = 32
api.geom.fontWidths = {
	ARIALN = {
		3.28, 3.28, 4.10, 5.83, 5.83, 9.11, 7.38, 2.46, 4.10, 4.10, 4.18, 6.56,
		3.28, 4.10, 3.28, 3.28, 5.83, 5.66, 5.83, 5.83, 5.83, 5.83, 5.83, 5.83,
		5.83, 5.83, 3.28, 3.28, 6.56, 6.56, 6.56, 5.83, 10.75, 7.47, 7.38, 7.47,
		7.47, 7.38, 6.56, 8.21, 7.38, 3.28, 5.74, 7.47, 5.83, 9.03, 7.38, 8.29,
		7.38, 8.29, 7.47, 7.38, 6.65, 7.38, 7.47, 9.93, 7.47, 7.47, 6.65, 3.36,
		3.28, 3.28, 5.01, 5.83, 4.02, 5.83, 5.83, 5.83, 5.74, 5.83, 3.36, 5.74,
		5.74, 2.46, 2.46, 5.83, 2.46, 9.03, 5.74, 5.83, 5.83, 5.74, 4.18, 5.74,
		3.36, 5.74, 5.74, 7.47, 5.83, 5.83, 5.74, 4.10, 3.28, 4.10, 6.56,
	},
	FRIZ = {
		3.28, 5.66, 8.04, 8.29, 7.38, 9.85, 10.83, 5.58, 4.18, 4.10, 8.12, 8.21,
		3.28, 5.01, 3.28, 5.74, 8.21, 6.56, 8.21, 8.21, 8.29, 8.21, 8.21, 8.21,
		8.29, 8.21, 3.28, 3.28, 6.65, 8.21, 6.65, 6.65, 11.41, 9.93, 8.21, 9.03,
		9.85, 7.47, 6.56, 9.85, 9.93, 4.10, 4.10, 8.37, 7.47, 13.13, 9.93, 10.75,
		7.47, 10.91, 8.37, 7.47, 7.47, 9.85, 8.29, 13.13, 9.11, 8.29, 8.29, 4.92,
		5.09, 4.18, 6.65, 6.56, 6.48, 7.47, 7.47, 6.65, 8.21, 7.47, 5.01, 8.29,
		7.47, 3.36, 3.28, 6.73, 3.36, 11.57, 7.47, 8.21, 8.21, 8.21, 5.01, 6.56,
		5.01, 7.47, 7.47, 10.75, 7.47, 7.47, 6.65, 4.92, 6.40, 4.92, 8.94,
	},
}
-- "The quick brown fox 0123456789" measured in the client, to check the tables.
api.geom.fontSamples = {
	ARIALN = { { size = 11, width = 134.56, height = 10.67 }, { size = 12, width = 158.36, height = 12.31 }, { size = 14, width = 176.41, height = 13.95 }, { size = 20, width = 245.33, height = 19.69 } },
	FRIZ = { { size = 11, width = 184.62, height = 10.67 }, { size = 12, width = 205.95, height = 12.31 }, { size = 14, width = 233.85, height = 13.95 }, { size = 20, width = 329.85, height = 19.69 } },
}

function api.geom.font_name(path)
	if type(path) == "string" and string.find(string.upper(path), "FRIZ", 1, true) then
		return "FRIZ"
	end
	return "ARIALN"
end

function api.geom.font_size(region)
	if type(region.fontSize) == "number" then
		return region.fontSize
	end
	if region.fontObject == "GameFontNormalSmall" then
		return 10
	end
	return 12
end

-- Width in unscaled units of one line of text, ignoring wrapping.
function api.geom.text_width(text, size, path)
	if type(text) ~= "string" or text == "" then
		return 0
	end
	local extra = 0
	local plain = string.gsub(text, "|c%x%x%x%x%x%x%x%x", "")
	plain = string.gsub(plain, "|r", "")
	plain = string.gsub(plain, "|T[^|]-|t", function(tag)
		extra = extra + (tonumber(string.match(tag, ":(%d+)")) or size)
		return ""
	end)
	plain = string.gsub(plain, "||", "|")
	local widths = api.geom.fontWidths[api.geom.font_name(path)]
	local total = 0
	local i = 1
	while i <= #plain do
		local byte = string.byte(plain, i)
		if byte >= 192 then
			-- One character outside ASCII: about as wide as a lower-case letter.
			total = total + widths[string.byte("n") - api.geom.FONT_FIRST + 1]
		elseif byte >= 32 and byte < 127 then
			total = total + widths[byte - api.geom.FONT_FIRST + 1]
		end
		i = i + 1
	end
	return total * size / api.geom.FONT_PROBE_SIZE + extra
end

-- Returns unbounded width, shown width, shown height and whether text is cut off.
function api.geom.text_metrics(region)
	local size = api.geom.font_size(region)
	local unbounded = api.geom.text_width(region.text, size, region.fontPath)
	-- The client reports a line about as tall as the font size.
	local lineHeight = size
	local boxW = region.width
	if type(boxW) ~= "number" or boxW <= 0 then
		return unbounded, unbounded, lineHeight, false
	end
	if unbounded <= boxW then
		return unbounded, unbounded, lineHeight, false
	end
	if region.wordWrap == false or (type(region.maxLines) == "number" and region.maxLines == 1) then
		return unbounded, boxW, lineHeight, true
	end
	local lines = math.ceil(unbounded / boxW)
	local truncated = false
	if type(region.maxLines) == "number" and region.maxLines > 0 and lines > region.maxLines then
		lines = region.maxLines
		truncated = true
	end
	if type(region.height) == "number" and region.height > 0 and lines * lineHeight > region.height + 0.5 then
		truncated = true
	end
	return unbounded, boxW, lines * lineHeight, truncated
end

function api.geom.scale(region)
	local scale = 1
	local node = region
	local guard = 0
	while type(node) == "table" and guard < 64 do
		if type(node.scale) == "number" then
			scale = scale * node.scale
		end
		node = node.parent
		guard = guard + 1
	end
	return scale
end

function api.geom.natural_size(region)
	if region.regionType == "FontString" then
		local _, shownW, shownH = api.geom.text_metrics(region)
		local w = region.width
		if type(w) ~= "number" or w <= 0 then
			w = shownW
		end
		local h = region.height
		if type(h) ~= "number" or h <= 0 then
			h = shownH
		end
		return w, h
	end
	return region.width or 0, region.height or 0
end

function api.geom.screen()
	return { l = 0, b = 0, r = api.screenWidth, t = api.screenHeight }
end

-- Screen rectangle { l, b, r, t } for a frame or region, or nil when it has no anchors.
function api.geom.rect(region, depth)
	depth = depth or 0
	if type(region) == "string" then
		region = _G[region]
	end
	if type(region) ~= "table" or depth > 48 then
		return nil
	end
	if region == UIParent or region == _G.WorldFrame then
		return api.geom.screen()
	end
	if type(region.scrollOwner) == "table" and region.scrollOwner.scrollChild == region then
		local owner = api.geom.rect(region.scrollOwner, depth + 1)
		if owner == nil then
			return nil
		end
		local s = api.geom.scale(region)
		local w, h = api.geom.natural_size(region)
		local left = owner.l - (region.scrollOwner.horizontalScroll or 0) * s
		local top = owner.t + (region.scrollOwner.verticalScroll or 0) * s
		return { l = left, b = top - h * s, r = left + w * s, t = top }
	end
	if region.allPoints ~= nil then
		return api.geom.rect(region.allPoints, depth + 1)
	end
	local points = region.points
	if type(points) ~= "table" or #points == 0 then
		return nil
	end
	local s = api.geom.scale(region)
	local w, h = api.geom.natural_size(region)
	w, h = w * s, h * s
	local left, right, cx, top, bottom, cy
	local i = 1
	while i <= #points do
		local p = points[i]
		local point = p[1]
		local relTo, relPoint, x, y
		local explicitRel = false
		if type(p[2]) == "number" then
			x, y = p[2], p[3]
		else
			relTo = p[2]
			if type(p[3]) == "string" then
				relPoint, x, y = p[3], p[4], p[5]
				explicitRel = true
			else
				x, y = p[3], p[4]
			end
		end
		relPoint = relPoint or point
		x = type(x) == "number" and x or 0
		y = type(y) == "number" and y or 0
		-- Anchored to something that is not laid out itself: the client draws nothing.
		local anchor
		if relTo ~= nil then
			anchor = api.geom.rect(relTo, depth + 1)
		elseif explicitRel or region.parent == nil then
			anchor = api.geom.screen()
		else
			anchor = api.geom.rect(region.parent, depth + 1)
		end
		if anchor == nil then
			return nil
		end
		local ax
		if string.find(relPoint, "LEFT", 1, true) then
			ax = anchor.l
		elseif string.find(relPoint, "RIGHT", 1, true) then
			ax = anchor.r
		else
			ax = (anchor.l + anchor.r) / 2
		end
		local ay
		if string.find(relPoint, "TOP", 1, true) then
			ay = anchor.t
		elseif string.find(relPoint, "BOTTOM", 1, true) then
			ay = anchor.b
		else
			ay = (anchor.b + anchor.t) / 2
		end
		ax = ax + x * s
		ay = ay + y * s
		if string.find(point, "LEFT", 1, true) then
			left = ax
		elseif string.find(point, "RIGHT", 1, true) then
			right = ax
		else
			cx = ax
		end
		if string.find(point, "TOP", 1, true) then
			top = ay
		elseif string.find(point, "BOTTOM", 1, true) then
			bottom = ay
		else
			cy = ay
		end
		i = i + 1
	end
	if left ~= nil and right ~= nil then
		w = right - left
	elseif left ~= nil then
		right = left + w
	elseif right ~= nil then
		left = right - w
	elseif cx ~= nil then
		left = cx - w / 2
		right = cx + w / 2
	else
		return nil
	end
	if top ~= nil and bottom ~= nil then
		h = top - bottom
	elseif top ~= nil then
		bottom = top - h
	elseif bottom ~= nil then
		top = bottom + h
	elseif cy ~= nil then
		bottom = cy - h / 2
		top = cy + h / 2
	else
		return nil
	end
	return { l = left, b = bottom, r = right, t = top }
end

-- The methods every frame and region shares with the real client.
function api.geom.install(obj)
	function obj:GetRect()
		local rect = api.geom.rect(self)
		if rect == nil then
			return nil
		end
		local s = api.geom.scale(self)
		return rect.l / s, rect.b / s, (rect.r - rect.l) / s, (rect.t - rect.b) / s
	end
	function obj:IsVisible()
		local node = self
		local guard = 0
		while type(node) == "table" and guard < 64 do
			if node.shown == false then
				return false
			end
			node = node.parent
			guard = guard + 1
		end
		return true
	end
end

local function make_region(parent, regionType)
	local region = {
		parent = parent,
		regionType = regionType,
		points = {},
		shown = true,
		text = "",
	}
	function region:SetPoint(...)
		self.points[#self.points + 1] = { ... }
	end
	function region:GetPoint(index)
		local p = self.points[index or 1]
		if not p then
			return nil
		end
		return p[1], p[2], p[3], p[4], p[5]
	end
	function region:ClearAllPoints()
		self.points = {}
	end
	function region:SetAllPoints(target)
		self.allPoints = target or parent
	end
	function region:SetSize(w, h)
		self.width = w
		self.height = h
	end
	function region:SetWidth(w)
		self.width = w
	end
	function region:SetHeight(h)
		self.height = h
	end
	function region:GetWidth()
		return self.width or 0
	end
	function region:GetHeight()
		return self.height or 0
	end
	function region:GetParent()
		return self.parent
	end
	function region:Show()
		self.shown = true
	end
	function region:Hide()
		self.shown = false
	end
	function region:IsShown()
		return self.shown ~= false
	end
	function region:SetDrawLayer(layer, subLevel)
		self.drawLayer = layer
		self.subLevel = subLevel
	end
	function region:SetColorTexture(r, g, b, a)
		self.color = { r, g, b, a }
	end
	function region:SetVertexColor(r, g, b, a)
		self.vertexColor = { r, g, b, a }
	end
	function region:SetTexture(path, wrapH, wrapV)
		self.texture = path
		self.wrapH = wrapH
		self.wrapV = wrapV
	end
	function region:SetHorizTile(on)
		self.horizTile = on == true
	end
	function region:SetVertTile(on)
		self.vertTile = on == true
	end
	function region:GetTextureFileWidth()
		if type(self.texture) == "string" and string.find(self.texture, "Banner", 1, true) then
			return 1024
		end
		if type(self.texture) == "string" and string.find(self.texture, "FloorTile", 1, true) then
			return 1024
		end
		if type(self.texture) == "string" and string.find(self.texture, "Floor", 1, true) then
			return 512
		end
		return 256
	end
	function region:SetBlendMode(mode)
		self.blendMode = mode
	end
	function region:GetBlendMode()
		return self.blendMode or "BLEND"
	end
	function region:SetShadowOffset(x, y)
		self.shadowOffset = { x, y }
	end
	function region:SetShadowColor(r, g, b, a)
		self.shadowColor = { r, g, b, a }
	end
	function region:SetMask(path)
		self.mask = path
	end
	function region:SetTexCoord(...)
		self.texCoord = { ... }
	end
	function region:SetRotation(radians)
		self.rotation = radians
	end
	function region:GetRotation()
		return self.rotation or 0
	end
	function region:SetText(text)
		if self.regionType == "FontString" and self.fontPath == nil and self.fontObject == nil then
			error("FontString:SetText(): Font not set")
		end
		self.text = text
	end
	function region:GetText()
		return self.text
	end
	function region:SetFontObject(obj)
		self.fontObject = obj
	end
	function region:GetFontObject()
		return self.fontObject
	end
	function region:SetFont(path, size, flags)
		self.fontPath = path
		self.fontSize = size
		self.fontFlags = flags
	end
	function region:GetFont()
		return self.fontPath, self.fontSize, self.fontFlags
	end
	function region:SetJustifyH(j)
		self.justifyH = j
	end
	function region:SetTextColor(r, g, b, a)
		self.textColor = { r, g, b, a }
	end
	function region:SetAlpha(alpha)
		self.alpha = alpha
	end
	function region:SetJustifyV(j)
		self.justifyV = j
	end
	function region:SetWordWrap(enabled)
		self.wordWrap = enabled and true or false
	end
	function region:SetStartPoint(...)
		self.startPoint = { ... }
	end
	function region:SetEndPoint(...)
		self.endPoint = { ... }
	end
	function region:SetThickness(value)
		self.thickness = value
	end
	function region:SetParent(newParent)
		self.parent = newParent
	end
	function region:GetObjectType()
		return self.regionType
	end
	function region:GetEffectiveScale()
		return api.geom.scale(self)
	end
	function region:GetStringWidth()
		local _, shown = api.geom.text_metrics(self)
		return shown
	end
	function region:GetUnboundedStringWidth()
		return (api.geom.text_metrics(self))
	end
	function region:GetStringHeight()
		local _, _, height = api.geom.text_metrics(self)
		return height
	end
	function region:IsTruncated()
		local _, _, _, truncated = api.geom.text_metrics(self)
		return truncated
	end
	function region:SetMaxLines(n)
		self.maxLines = n
	end
	function region:GetJustifyH()
		return self.justifyH or "CENTER"
	end
	function region:GetJustifyV()
		return self.justifyV or "MIDDLE"
	end
	api.geom.install(region)
	return region
end

function CreateFrame(frameType, name, parent, template)
	local frame = {
		frameType = frameType or "Frame",
		name = name,
		parent = parent,
		template = template,
		events = {},
		scripts = {},
		points = {},
		shown = true,
		width = 0,
		height = 0,
		children = {},
		lines = {},
		textures = {},
		fontStrings = {},
		minValue = 0,
		maxValue = 0,
		value = 0,
	}
	function frame:RegisterEvent(event)
		api.registerAttempts[event] = true
		if api.unknownEvents[event] == true then
			error('Frame:RegisterEvent(): Attempt to register unknown event "' .. tostring(event) .. '"')
		end
		self.events[event] = true
		api.registered[event] = true
	end
	function frame:UnregisterEvent(event)
		self.events[event] = nil
	end
	function frame:UnregisterAllEvents()
		self.events = {}
	end
	function frame:SetScript(scriptName, fn)
		self.scripts[scriptName] = fn
		if scriptName == "OnEvent" then
			api.OnEvent = fn
		end
	end
	function frame:HookScript(scriptName, fn)
		local prev = self.scripts[scriptName]
		self.scripts[scriptName] = function(...)
			if type(prev) == "function" then
				prev(...)
			end
			if type(fn) == "function" then
				fn(...)
			end
		end
		if scriptName == "OnEvent" then
			api.OnEvent = self.scripts[scriptName]
		end
		self.hookScripts = self.hookScripts or {}
		self.hookScripts[#self.hookScripts + 1] = scriptName
		api.hookScripts = api.hookScripts or {}
		api.hookScripts[#api.hookScripts + 1] = { frame = self, scriptName = scriptName }
	end
	function frame:GetScript(scriptName)
		return self.scripts[scriptName]
	end
	function frame:SetPoint(...)
		self.points[#self.points + 1] = { ... }
		self.ops = self.ops or {}
		self.ops[#self.ops + 1] = { op = "point", scale = self.scale or 1 }
	end
	function frame:ClearAllPoints()
		self.points = {}
	end
	function frame:GetPoint(index)
		local p = self.points[index or 1]
		if not p then
			return nil
		end
		return p[1], p[2], p[3], p[4], p[5]
	end
	function frame:SetSize(w, h)
		self.width = w
		self.height = h
	end
	function frame:SetWidth(w)
		self.width = w
	end
	function frame:SetHeight(h)
		self.height = h
	end
	function frame:GetWidth()
		return self.width or 0
	end
	function frame:GetHeight()
		return self.height or 0
	end
	function frame:GetSize()
		return self.width or 0, self.height or 0
	end
	function frame:SetParent(newParent)
		self.parent = newParent
		api.parentSets = api.parentSets or {}
		api.parentSets[#api.parentSets + 1] = { frame = self, parent = newParent }
		if type(newParent) == "table" then
			newParent.children = newParent.children or {}
			newParent.children[#newParent.children + 1] = self
		end
	end
	function frame:GetParent()
		return self.parent
	end
	function frame:SetID(id)
		self.id = id
	end
	function frame:GetID()
		return self.id
	end
	function frame:GetBagID()
		return self.bagID
	end
	function frame:SetAttribute(key, value)
		self.attributes = self.attributes or {}
		self.attributes[key] = value
		api.attributeSets = api.attributeSets or {}
		api.attributeSets[#api.attributeSets + 1] = { frame = self, key = key, value = value }
	end
	function frame:GetItem()
		return self.displayedName, self.displayedLink
	end
	function frame:Show()
		local wasHidden = self.shown == false
		self.shown = true
		if wasHidden then
			local onShow = self.scripts and self.scripts.OnShow
			if type(onShow) == "function" then
				onShow(self)
			end
		end
	end
	function frame:Hide()
		if self.shown == false then
			return
		end
		self.shown = false
		local onHide = self.scripts and self.scripts.OnHide
		if type(onHide) == "function" then
			onHide(self)
		end
		-- Hiding a parent does not change a child's own shown flag in the client: the
		-- child keeps IsShown() and loses IsVisible(). Its OnHide still runs.
		local function notify(node, depth)
			if type(node.children) ~= "table" or depth > 32 then
				return
			end
			local i = 1
			while i <= #node.children do
				local child = node.children[i]
				if type(child) == "table" and child.parent == node and child.shown ~= false then
					local childHide = child.scripts and child.scripts.OnHide
					if type(childHide) == "function" then
						childHide(child)
					end
					notify(child, depth + 1)
				end
				i = i + 1
			end
		end
		notify(self, 0)
	end
	function frame:IsShown()
		return self.shown ~= false
	end
	function frame:SetShown(shown)
		self.shown = shown and true or false
	end
	function frame:EnableMouse(enabled)
		self.mouseEnabled = enabled and true or false
	end
	function frame:IsMouseEnabled()
		if self.mouseEnabled ~= nil then
			return self.mouseEnabled
		end
		local t = self.frameType
		return t == "Button" or t == "CheckButton" or t == "EditBox" or t == "Slider"
	end
	function frame:EnableMouseWheel(enabled)
		self.mouseWheelEnabled = enabled and true or false
	end
	function frame:EnableKeyboard(enabled)
		self.keyboardEnabled = enabled and true or false
	end
	function frame:SetMovable(enabled)
		self.movable = enabled and true or false
	end
	function frame:SetResizable(enabled)
		self.resizable = enabled and true or false
	end
	function frame:SetClampedToScreen(enabled)
		self.clampedToScreen = enabled and true or false
	end
	function frame:SetToplevel(enabled)
		self.toplevel = enabled and true or false
	end
	function frame:SetDontSavePosition(enabled)
		self.dontSavePosition = enabled and true or false
	end
	function frame:RegisterForDrag(...)
		self.dragButtons = { ... }
	end
	function frame:RegisterForClicks(...)
		self.clickButtons = { ... }
	end
	function frame:StartMoving()
		self.moving = true
	end
	function frame:StopMovingOrSizing()
		self.moving = false
	end
	function frame:SetUserPlaced(enabled)
		self.userPlaced = enabled and true or false
	end
	function frame:GetCenter()
		return (self.width or 0) / 2, (self.height or 0) / 2
	end
	function frame:GetEffectiveScale()
		return api.geom.scale(self)
	end
	function frame:GetChildren()
		local out = {}
		local seen = {}
		local i = 1
		while i <= #self.children do
			local child = self.children[i]
			if type(child) == "table" and child.parent == self and seen[child] ~= true then
				seen[child] = true
				out[#out + 1] = child
			end
			i = i + 1
		end
		return unpack(out)
	end
	function frame:GetRegions()
		local out = {}
		local lists = { self.textures, self.fontStrings, self.lines }
		local l = 1
		while l <= #lists do
			local list = lists[l]
			local i = 1
			while i <= #list do
				if list[i].parent == self then
					out[#out + 1] = list[i]
				end
				i = i + 1
			end
			l = l + 1
		end
		return unpack(out)
	end
	function frame:SetClipsChildren(on)
		self.clipsChildren = on and true or false
	end
	function frame:DoesClipChildren()
		return self.clipsChildren == true
	end
	api.geom.install(frame)
	function frame:SetScale(scale)
		self.scale = scale
		self.ops = self.ops or {}
		self.ops[#self.ops + 1] = { op = "scale", scale = scale }
	end
	function frame:GetScale()
		return self.scale or 1
	end
	function frame:GetLeft()
		local w = self.width or 0
		local scale = self.scale or 1
		local x = 0
		local point = self.points and self.points[1]
		if type(point) == "table" and type(point[4]) == "number" then
			x = point[4]
		end
		local relTo = type(point) == "table" and point[2]
		local relPoint = type(point) == "table" and (point[3] or point[1])
		if relTo == UIParent or relTo == _G.WorldFrame then
			local sw = (api.screenWidth or 1920) / scale
			if relPoint == "CENTER" or relPoint == "TOP" or relPoint == "BOTTOM" then
				x = x + sw / 2
			elseif relPoint == "TOPRIGHT" or relPoint == "RIGHT" or relPoint == "BOTTOMRIGHT" then
				x = x + sw
			end
		end
		local p = type(point) == "table" and point[1]
		if p == "CENTER" or p == "TOP" or p == "BOTTOM" then
			return x - (w / 2) * scale
		end
		if p == "TOPRIGHT" or p == "RIGHT" or p == "BOTTOMRIGHT" then
			return x - w * scale
		end
		return x
	end
	function frame:GetRight()
		return self:GetLeft() + (self.width or 0) * (self.scale or 1)
	end
	function frame:GetBottom()
		local h = self.height or 0
		local scale = self.scale or 1
		local y = 0
		local point = self.points and self.points[1]
		if type(point) == "table" and type(point[5]) == "number" then
			y = point[5]
		end
		local relTo = type(point) == "table" and point[2]
		local relPoint = type(point) == "table" and (point[3] or point[1])
		if relTo == UIParent or relTo == _G.WorldFrame then
			local sh = (api.screenHeight or 1080) / scale
			if relPoint == "CENTER" or relPoint == "LEFT" or relPoint == "RIGHT" then
				y = y + sh / 2
			elseif relPoint == "TOPLEFT" or relPoint == "TOP" or relPoint == "TOPRIGHT" then
				y = y + sh
			end
		end
		local p = type(point) == "table" and point[1]
		if p == "CENTER" or p == "LEFT" or p == "RIGHT" then
			return y - (h / 2) * scale
		end
		if p == "TOPLEFT" or p == "TOP" or p == "TOPRIGHT" then
			return y - h * scale
		end
		return y
	end
	function frame:GetTop()
		return self:GetBottom() + (self.height or 0) * (self.scale or 1)
	end
	function frame:SetAlpha(alpha)
		self.alpha = alpha
	end
	function frame:Raise()
		self.raised = true
	end
	function frame:SetPropagateKeyboardInput(enabled)
		self.propagateKeyboard = enabled and true or false
	end
	function frame:SetOwner(owner, anchor)
		self.owner = owner
		self.anchor = anchor
		self.lines = {}
	end
	function frame:GetOwner()
		return self.owner
	end
	function frame:SetBagItem(bag, slot)
		self.setBagItem = { bag, slot }
	end
	function frame:AddLine(text, r, g, b, wrap)
		self.lines = self.lines or {}
		self.lines[#self.lines + 1] = { left = text, r = r, g = g, b = b, wrap = wrap }
		local name = self.name
		if type(name) == "string" then
			local key = name .. "TextLeft" .. tostring(#self.lines)
			if type(_G[key]) ~= "table" and type(self.CreateFontString) == "function" then
				_G[key] = self:CreateFontString(key, "ARTWORK")
			end
		end
	end
	function frame:AddDoubleLine(left, right, lr, lg, lb, rr, rg, rb)
		self.lines = self.lines or {}
		self.lines[#self.lines + 1] = {
			left = left,
			right = right,
			lr = lr,
			lg = lg,
			lb = lb,
			rr = rr,
			rg = rg,
			rb = rb,
		}
		local name = self.name
		if type(name) == "string" and type(self.CreateFontString) == "function" then
			local n = #self.lines
			local leftKey = name .. "TextLeft" .. tostring(n)
			local rightKey = name .. "TextRight" .. tostring(n)
			if type(_G[leftKey]) ~= "table" then
				_G[leftKey] = self:CreateFontString(leftKey, "ARTWORK")
			end
			if type(_G[rightKey]) ~= "table" then
				_G[rightKey] = self:CreateFontString(rightKey, "ARTWORK")
			end
		end
	end
	function frame:ClearLines()
		self.lines = {}
	end
	function frame:NumLines()
		if self.lines == nil then
			return 0
		end
		return #self.lines
	end
	function frame:SetFrameStrata(strata)
		self.frameStrata = strata
	end
	function frame:GetFrameStrata()
		if self.frameStrata ~= nil then
			return self.frameStrata
		end
		if self.parent ~= nil and type(self.parent.GetFrameStrata) == "function" then
			return self.parent:GetFrameStrata()
		end
		return "MEDIUM"
	end
	function frame:SetFrameLevel(level)
		self.frameLevel = level
	end
	function frame:GetFrameLevel()
		if type(self.frameLevel) == "number" then
			return self.frameLevel
		end
		if self.parent ~= nil and type(self.parent.GetFrameLevel) == "function" then
			return (self.parent:GetFrameLevel() or 0) + 1
		end
		return 0
	end
	function frame:GetName()
		return self.name
	end
	function frame:GetObjectType()
		return self.frameType or "Frame"
	end
	function frame:IsObjectType(objectType)
		return self:GetObjectType() == objectType
	end
	function frame:SetScrollChild(child)
		if api.ignoreScrollChild then
			return
		end
		self.scrollChild = child
		if child then
			child.parent = self
			child.scrollOwner = self
			local known = false
			local i = 1
			while i <= #self.children do
				if self.children[i] == child then
					known = true
				end
				i = i + 1
			end
			if not known then
				self.children[#self.children + 1] = child
			end
		end
	end
	function frame:GetScrollChild()
		return self.scrollChild
	end
	function frame:SetVerticalScroll(offset)
		self.verticalScroll = offset
	end
	function frame:GetVerticalScroll()
		return self.verticalScroll or 0
	end
	function frame:SetHorizontalScroll(offset)
		self.horizontalScroll = offset
	end
	function frame:GetHorizontalScroll()
		return self.horizontalScroll or 0
	end
	function frame:SetMinMaxValues(minValue, maxValue)
		self.minValue = minValue
		self.maxValue = maxValue
	end
	function frame:GetMinMaxValues()
		return self.minValue, self.maxValue
	end
	function frame:SetValue(value)
		self.value = value
		local handler = self.scripts and self.scripts.OnValueChanged
		if type(handler) == "function" then
			handler(self, value)
		end
	end
	function frame:GetValue()
		return self.value
	end
	function frame:SetValueStep(step)
		self.valueStep = step
	end
	function frame:SetOrientation(orientation)
		self.orientation = orientation
	end
	function frame:SetObeyStepOnDrag(obey)
		self.obeyStepOnDrag = obey and true or false
	end
	function frame:SetThumbTexture(texture)
		self.thumbTexture = texture
	end
	function frame:GetThumbTexture()
		return self.thumbTexture
	end
	function frame:SetText(text)
		self.text = text
		local handler = self.scripts and self.scripts.OnTextChanged
		if type(handler) == "function" then
			handler(self, false)
		end
	end
	function frame:GetText()
		return self.text or ""
	end
	function frame:SetAutoFocus(enabled)
		self.autoFocus = enabled and true or false
	end
	function frame:HasFocus()
		return self.focused == true
	end
	function frame:SetFocus()
		self.focused = true
		local handler = self.scripts and self.scripts.OnEditFocusGained
		if type(handler) == "function" then
			handler(self)
		end
	end
	function frame:ClearFocus()
		local was = self.focused == true
		self.focused = false
		if was then
			local handler = self.scripts and self.scripts.OnEditFocusLost
			if type(handler) == "function" then
				handler(self)
			end
		end
	end
	function frame:SetFont(path, size, flags)
		self.fontPath = path
		self.fontSize = size
		self.fontFlags = flags
	end
	function frame:GetFont()
		return self.fontPath, self.fontSize, self.fontFlags
	end
	function frame:SetFontObject(obj)
		self.fontObject = obj
	end
	function frame:SetTextColor(r, g, b, a)
		self.textColor = { r, g, b, a }
	end
	function frame:SetEnabled(enabled)
		self.enabled = enabled ~= false
	end
	function frame:IsEnabled()
		return self.enabled ~= false
	end
	function frame:Enable()
		self:SetEnabled(true)
	end
	function frame:Disable()
		self:SetEnabled(false)
	end
	function frame:SetMaxLetters(n)
		self.maxLetters = n
	end
	function frame:SetTextInsets(...)
		self.textInsets = { ... }
	end
	function frame:SetAllPoints(target)
		self.allPoints = target or self.parent
	end
	function frame:SetNormalTexture(texture)
		self.normalTexture = texture
	end
	function frame:SetPushedTexture(texture)
		self.pushedTexture = texture
	end
	function frame:SetHighlightTexture(texture)
		self.highlightTexture = texture
	end
	function frame:CreateTexture(regionName, layer, _template, subLevel)
		local texture = make_region(self, "Texture")
		texture.name = regionName
		texture.drawLayer = layer
		texture.subLevel = subLevel
		self.textures[#self.textures + 1] = texture
		return texture
	end
	function frame:CreateFontString(regionName, layer)
		local fs = make_region(self, "FontString")
		fs.name = regionName
		fs.drawLayer = layer
		self.fontStrings[#self.fontStrings + 1] = fs
		return fs
	end
	function frame:CreateLine(regionName, layer, _template, subLevel)
		local line = make_region(self, "Line")
		line.name = regionName
		line.drawLayer = layer
		line.subLevel = subLevel
		line.thickness = 1
		self.lines[#self.lines + 1] = line
		return line
	end
	if type(parent) == "table" then
		parent.children = parent.children or {}
		parent.children[#parent.children + 1] = frame
	end
	if name then
		_G[name] = frame
	end
	api.frames = api.frames or {}
	api.frames[#api.frames + 1] = frame
	return frame
end

function print(message)
	api.messages[#api.messages + 1] = tostring(message)
end

-- The client formats date() without "!" in the player's local time. The mock uses a
-- fixed offset from UTC (api.utcOffsetSeconds, default 0) so results do not depend
-- on the machine that runs the tests.
function date(fmt, ts)
	if type(fmt) == "string" and string.sub(fmt, 1, 1) ~= "!" and type(ts) == "number" then
		return os.date("!" .. fmt, ts + (api.utcOffsetSeconds or 0))
	end
	return os.date(fmt, ts)
end

function GetServerTime()
	return api.serverTime
end

function GetTime()
	return api.now
end

local function item_key(value)
	if type(value) == "number" then
		return value
	end
	if type(value) == "string" then
		return tonumber(string.match(value, "item:(%d+)")) or tonumber(value)
	end
	return nil
end

function GetItemInfo(id)
	id = item_key(id)
	local row = api.itemInfo and api.itemInfo[id]
	if type(row) ~= "table" or row.cached == false then
		return nil
	end
	return row.name,
		"item:" .. tostring(id),
		row.quality,
		row.itemLevel,
		row.minLevel,
		row.className,
		row.subClassName,
		row.stackCount,
		row.equipLoc,
		row.texture,
		row.vendorPrice,
		row.classID,
		row.subclassID,
		row.bindType
end

function GetItemIcon(id)
	id = item_key(id)
	local row = api.itemInfo and api.itemInfo[id]
	if type(row) ~= "table" then
		return nil
	end
	if type(row.texture) == "string" or type(row.texture) == "number" then
		return row.texture
	end
	return "Interface\\Icons\\INV_Misc_QuestionMark"
end

function GetItemInfoInstant(id)
	id = item_key(id)
	local row = api.itemInfo and api.itemInfo[id]
	if type(row) ~= "table" then
		return nil
	end
	return id, row.className, row.subClassName, row.equipLoc, row.texture, row.classID, row.subclassID
end

function GetDetailedItemLevelInfo(id)
	id = item_key(id)
	local row = api.itemInfo and api.itemInfo[id]
	if type(row) ~= "table" or row.cached == false or type(row.itemLevel) ~= "number" then
		return nil
	end
	return row.itemLevel, false, row.itemLevel
end

function IsSpellKnown(spellID)
	return api.knownSpells[spellID] == true
end

function CastSpellByName(name)
	api.spellCasts[#api.spellCasts + 1] = name
end

function CastSpellByID(spellID)
	api.spellCasts[#api.spellCasts + 1] = spellID
end

function IsLoggedIn()
	return true
end

function InCombatLockdown()
	return api.inCombat == true
end

function GetBuildInfo()
	return "1.60.1", "70938", "Nov 13 2026", 16001
end

function GetRealmName()
	return api.realm
end

function GetNormalizedRealmName()
	return api.normalizedRealm
end

function GetRealZoneText()
	return api.zone
end

function GetSubZoneText()
	return api.subzone
end

function GetXPExhaustion()
	return api.rested
end

function GetMoney()
	if api.on_money then
		api.on_money()
	end
	return api.money
end

function GetRepairAllCost()
	return api.repairCost or 0, api.canRepair == true
end

function CanMerchantRepair()
	return api.canRepair == true
end

function GetInboxNumItems()
	if type(api.inbox) ~= "table" then
		return 0, 0
	end
	return #api.inbox, #api.inbox
end

function GetInboxHeaderInfo(index)
	local row = api.inbox and api.inbox[index]
	if type(row) ~= "table" then
		return nil
	end
	return nil, nil, row.sender, row.subject, row.money or 0, row.cod or 0, 30, row.hasItem, true, row.wasReturned == true, false, false, false
end

function GetInboxInvoiceInfo(index)
	local row = api.inbox and api.inbox[index]
	if type(row) ~= "table" or row.invoiceType == nil then
		return nil
	end
	return row.invoiceType, row.itemName, row.playerName, row.bid, row.buyout, row.deposit, row.consignment
end

function GetNumBuybackItems()
	if type(api.buyback) ~= "table" then
		return 0
	end
	return #api.buyback
end

function GetBuybackItemInfo(index)
	local row = api.buyback and api.buyback[index]
	if type(row) ~= "table" then
		return nil
	end
	return row.name, nil, row.price, row.quantity
end

function TakeInboxMoney()
	error("TakeInboxMoney must not be called")
end

function TakeInboxItem()
	error("TakeInboxItem must not be called")
end

function RepairAllItems()
	error("RepairAllItems must not be called")
end

function GetRewardMoney()
	return api.questRewardMoney or 0
end

function GetQuestLogRewardMoney()
	return api.questLogRewardMoney or api.questRewardMoney or 0
end

function GetQuestReward()
	error("GetQuestReward must not be called")
end

function CompleteQuest()
	error("CompleteQuest must not be called")
end

function StartAuction()
	error("StartAuction must not be called")
end

function SendMail()
	error("SendMail must not be called")
end

function PickupMerchantItem()
	error("PickupMerchantItem must not be called")
end

function UseContainerItem()
	error("UseContainerItem must not be called")
end

function PickupContainerItem()
	error("PickupContainerItem must not be called")
end

function ClickMerchantItem()
	error("ClickMerchantItem must not be called")
end

function ClickAuctionSellItemButton()
	api.auctionatorCalls = api.auctionatorCalls or {}
	api.auctionatorCalls.sellSlot = (api.auctionatorCalls.sellSlot or 0) + 1
	error("ClickAuctionSellItemButton must not be called")
end

function GetCursorPosition()
	return api.cursorX or 0, api.cursorY or 0
end

function IsInInstance()
	return api.inInstance, api.instanceType
end

function UnitExists(unit)
	if unit == "player" then
		return true
	end
	if unit == "target" then
		return api.target ~= nil and api.target.exists == true
	end
	error("unit is not player: " .. tostring(unit))
end

function UnitIsUnit(a, b)
	if a == "target" and b == "player" then
		return api.target ~= nil and api.target.isSelf == true
	end
	if a == "player" and b == "player" then
		return true
	end
	error("unit is not player: " .. tostring(a))
end

function UnitIsPlayer(unit)
	if unit == "player" then
		return true
	end
	if unit == "target" then
		return api.target ~= nil and api.target.isPlayer == true
	end
	error("unit is not player: " .. tostring(unit))
end

function UnitClassification(unit)
	if unit == "target" then
		if api.target == nil then
			return nil
		end
		return api.target.classification
	end
	error("unit is not player: " .. tostring(unit))
end

function UnitName(unit)
	if unit == "target" then
		if api.target == nil then
			return nil
		end
		if api.target.secret == true then
			if issecretvalue ~= nil then
				return api.target.name
			end
			return nil
		end
		return api.target.name
	end
	player_only(unit)
	return api.name, api.unitRealm
end

function UnitGUID(unit)
	player_only(unit)
	return api.guid
end

function UnitLevel(unit)
	if unit == "target" then
		if api.target == nil then
			return nil
		end
		return api.target.level
	end
	player_only(unit)
	return api.level
end

function UnitXP(unit)
	player_only(unit)
	return api.xp
end

function UnitXPMax(unit)
	player_only(unit)
	return api.xpMax
end

function UnitRace(unit)
	player_only(unit)
	return "Night Elf", "NightElf", 4
end

function UnitClass(unit)
	player_only(unit)
	return "Rogue", "ROGUE", 4
end

function UnitAffectingCombat(unit)
	player_only(unit)
	return api.inCombat
end

function GetInventorySlotInfo(slotName)
	if slotName == "HEADSLOT" then
		return 1
	end
	if slotName == "MAINHANDSLOT" then
		return 16
	end
	return nil
end

function GetInventoryItemLink(unit, slot)
	player_only(unit)
	if api.inventoryFail == true then
		error("inventory unavailable")
	end
	return api.inventory[slot]
end

function api.degrade_logout()
	api.money = 0
	api.xp = 0
	api.xpMax = 0
	api.inventory = {
		[1] = nil,
		[16] = nil,
	}
	api.container = {}
	api.skills = {}
	api.quests = {
		{
			isHeader = false,
			questLogIndex = 2,
			questID = 500,
			title = "The First Quest",
			level = 0,
		},
	}
	api.objectives = {}
	api.questComplete = {}
	api.questFailed = {}
	api.completedQuestIDs = {}
	api.tradeSkillReady = false
	api.combatConfigID = nil
	api.activeConfigID = nil
end

function issecretvalue(value)
	return api.secrets[value] == true
end

function canaccessvalue(value)
	return api.secrets[value] ~= true
end

function issecrettable(tbl)
	return api.secretTables[tbl] == true
end

function canaccesstable(tbl)
	if api.deniedTables[tbl] == true then
		return false
	end
	if api.secretTables[tbl] == true then
		return false
	end
	return true
end

function api.bind_item_apis()
	GetItemInfo = function(id)
		id = item_key(id)
		local row = api.itemInfo and api.itemInfo[id]
		if type(row) ~= "table" or row.cached == false then
			return nil
		end
		return row.name,
			"item:" .. tostring(id),
			row.quality,
			row.itemLevel,
			row.minLevel,
			row.className,
			row.subClassName,
			row.stackCount,
			row.equipLoc,
			row.texture,
			row.vendorPrice,
			row.classID,
			row.subclassID,
			row.bindType
	end
	GetItemInfoInstant = function(id)
		id = item_key(id)
		local row = api.itemInfo and api.itemInfo[id]
		if type(row) ~= "table" then
			return nil
		end
		return id, row.className, row.subClassName, row.equipLoc, row.texture, row.classID, row.subclassID
	end
	GetItemIcon = function(id)
		id = item_key(id)
		local row = api.itemInfo and api.itemInfo[id]
		if type(row) ~= "table" then
			return nil
		end
		if type(row.texture) == "string" or type(row.texture) == "number" then
			return row.texture
		end
		return "Interface\\Icons\\INV_Misc_QuestionMark"
	end
	GetDetailedItemLevelInfo = function(id)
		id = item_key(id)
		local row = api.itemInfo and api.itemInfo[id]
		if type(row) ~= "table" or row.cached == false or type(row.itemLevel) ~= "number" then
			return nil
		end
		return row.itemLevel, false, row.itemLevel
	end
	IsSpellKnown = function(spellID)
		return api.knownSpells[spellID] == true
	end
	C_Item = {}
	function C_Item.GetItemInfo(id)
		return GetItemInfo(id)
	end
	function C_Item.GetItemNameByID(itemID)
		local row = api.itemInfo and api.itemInfo[itemID]
		if type(row) == "table" and type(row.name) == "string" then
			return row.name
		end
		return nil
	end
	function C_Item.GetItemIconByID(itemID)
		local row = api.itemInfo and api.itemInfo[itemID]
		if type(row) == "table" then
			if type(row.texture) == "string" or type(row.texture) == "number" then
				return row.texture
			end
			return "Interface\\Icons\\INV_Misc_QuestionMark"
		end
		return nil
	end
	function C_Item.GetItemInfoInstant(link)
		local id = item_key(link)
		local row = api.itemInfo and api.itemInfo[id]
		if type(row) ~= "table" then
			return nil
		end
		return id, row.className, row.subClassName, row.equipLoc, row.texture, row.classID, row.subclassID
	end
	function C_Item.IsBound(loc)
		if type(loc) ~= "table" then
			return nil
		end
		local slot = loc.equipmentSlot
		if slot ~= nil and api.inventoryBound[slot] ~= nil then
			return api.inventoryBound[slot]
		end
		if loc.bagID ~= nil and loc.slotIndex ~= nil then
			local bag = api.container[loc.bagID]
			if type(bag) == "table" and type(bag[loc.slotIndex]) == "table" then
				return bag[loc.slotIndex].isBound
			end
		end
		return true
	end
	function C_Item.DoesItemExist(loc)
		if type(loc) ~= "table" then
			return false
		end
		if loc.equipmentSlot ~= nil then
			return api.inventory[loc.equipmentSlot] ~= nil
		end
		if loc.bagID ~= nil and loc.slotIndex ~= nil then
			local bag = api.container[loc.bagID]
			return type(bag) == "table" and type(bag[loc.slotIndex]) == "table"
		end
		return false
	end
	function C_Item.GetItemLink(loc)
		if type(loc) ~= "table" then
			return nil
		end
		if loc.equipmentSlot ~= nil then
			return api.inventory[loc.equipmentSlot]
		end
		if loc.bagID ~= nil and loc.slotIndex ~= nil then
			local bag = api.container[loc.bagID]
			if type(bag) == "table" and type(bag[loc.slotIndex]) == "table" then
				return bag[loc.slotIndex].hyperlink
			end
		end
		return nil
	end
	function C_Item.GetStackCount(loc)
		if type(loc) ~= "table" then
			return nil
		end
		if loc.equipmentSlot ~= nil then
			if api.inventory[loc.equipmentSlot] == nil then
				return nil
			end
			return 1
		end
		if loc.bagID ~= nil and loc.slotIndex ~= nil then
			local bag = api.container[loc.bagID]
			if type(bag) == "table" and type(bag[loc.slotIndex]) == "table" then
				return bag[loc.slotIndex].stackCount
			end
		end
		return nil
	end
	function C_Item.IsItemDataCachedByID(itemID)
		local row = api.itemInfo and api.itemInfo[itemID]
		if type(row) ~= "table" then
			return false
		end
		return row.cached ~= false
	end
	function C_Item.RequestLoadItemDataByID(itemID)
		api.itemLoads[#api.itemLoads + 1] = itemID
	end
	function C_Item.GetItemQualityByID(itemID)
		local row = api.itemInfo and api.itemInfo[itemID]
		if type(row) ~= "table" or row.cached == false then
			return nil
		end
		return row.quality
	end
	function C_Item.GetItemInventoryTypeByID(itemID)
		local row = api.itemInfo and api.itemInfo[itemID]
		if type(row) ~= "table" then
			return nil
		end
		return row.equipLoc
	end
	function C_Item.GetCurrentItemLevel(loc)
		if type(loc) ~= "table" then
			return nil
		end
		local id
		if loc.equipmentSlot ~= nil then
			id = item_key(api.inventory[loc.equipmentSlot])
		elseif loc.bagID ~= nil and loc.slotIndex ~= nil then
			local bag = api.container[loc.bagID]
			if type(bag) == "table" and type(bag[loc.slotIndex]) == "table" then
				id = bag[loc.slotIndex].itemID
			end
		end
		local row = api.itemInfo and api.itemInfo[id]
		if type(row) ~= "table" or type(row.itemLevel) ~= "number" then
			return nil
		end
		if row.cached == false and row.currentItemLevel ~= true then
			return nil
		end
		return row.itemLevel
	end
	ItemLocation = {}
	function ItemLocation.CreateFromEquipmentSlot(self, slot)
		if self ~= ItemLocation then
			error("CreateFromEquipmentSlot expects ItemLocation as self")
		end
		if type(slot) ~= "number" then
			return nil
		end
		return { equipmentSlot = slot }
	end
	function ItemLocation.CreateFromBagAndSlot(self, bag, slot)
		if self ~= ItemLocation then
			error("CreateFromBagAndSlot expects ItemLocation as self")
		end
		return { bagID = bag, slotIndex = slot }
	end
	if C_Spell == nil then
		C_Spell = {}
	end
	function C_Spell.IsSpellKnown(spellID)
		return api.knownSpells[spellID] == true
	end
	function C_Spell.GetSpellInfo(spellID)
		local name = api.spellNames[spellID]
		if name == nil then
			return nil
		end
		return { name = name, spellID = spellID }
	end
end

function api.apply_forever_item_api_shape()
	GetItemInfo = nil
	GetItemInfoInstant = nil
	GetDetailedItemLevelInfo = nil
	if type(C_Item) == "table" then
		C_Item.GetItemInfo = nil
	end
	if type(C_Spell) == "table" then
		C_Spell.IsSpellKnown = nil
	end
end

C_Item = {}
ItemLocation = {}
api.bind_item_apis()

C_Map = {}
function C_Map.GetBestMapForUnit(unit)
	player_only(unit)
	if api.inInstance then
		return nil
	end
	return api.mapId
end

function C_Map.GetMapInfo(mapID)
	if mapID ~= api.mapId then
		return nil
	end
	return { mapID = mapID, name = api.mapName }
end

function C_Map.GetPlayerMapPosition(mapID, unit)
	player_only(unit)
	if mapID ~= api.mapId or api.inInstance then
		return nil
	end
	return { x = api.x, y = api.y }
end

function api.reload_lua_state()
	while #queue > 0 do
		table.remove(queue)
	end
	api.frames = {}
	api.registered = {}
	api.registerAttempts = {}
	api.reloadHooks = {}
	api.OnEvent = nil
	if type(TooltipDataProcessor) == "table" then
		TooltipDataProcessor.calls = {}
	end
end

function api.bind_container_apis()
	C_Container = {}
	C_Container.GetContainerNumSlots = function(bag)
		if api.containerEnumerate == false then
			return nil
		end
		if type(api.containerNumSlotsThrow) == "table" and api.containerNumSlotsThrow[bag] == true then
			error("GetContainerNumSlots failed")
		end
		return api.numSlots[bag] or 0
	end
	C_Container.GetContainerItemInfo = function(bag, slot)
		if type(api.containerItemInfoThrow) == "table" then
			local slots = api.containerItemInfoThrow[bag]
			if type(slots) == "table" and slots[slot] == true then
				error("GetContainerItemInfo failed")
			end
		end
		local slots = api.container[bag]
		if type(slots) ~= "table" then
			return nil
		end
		return slots[slot]
	end
	C_Container.GetContainerItemLink = function(bag, slot)
		local info = C_Container.GetContainerItemInfo(bag, slot)
		if type(info) ~= "table" then
			return nil
		end
		return info.hyperlink
	end
	C_Bank = {}
	C_Bank.CanViewBank = function()
		return api.canViewBank
	end
	C_Bank.FetchPurchasedBankTabIDs = function()
		if api.purchasedTabIDsThrow == true then
			error("FetchPurchasedBankTabIDs failed")
		end
		return api.purchasedTabIDs
	end
	C_Bank.FetchNumPurchasedBankTabs = function()
		if api.purchasedTabCountThrow == true then
			error("FetchNumPurchasedBankTabs failed")
		end
		return api.numPurchasedTabs
	end
end

api.bind_container_apis()

C_GameRules = {}
function C_GameRules.IsGameRuleActive(rule)
	if rule == Enum.GameRule.PvPRuleset then
		return api.pvp
	end
	return false
end

C_SkillInfo = {}
function C_SkillInfo.GetNumSkillLines()
	return #api.skills
end

function C_SkillInfo.GetSkillLineInfo(index)
	return api.skills[index]
end

C_SuperTrack = {}
function C_SuperTrack.GetSuperTrackedQuestID()
	return api.superTrackedQuestID
end

C_QuestLog = {}
function C_QuestLog.GetNumQuestLogEntries()
	return #api.quests
end
function C_QuestLog.GetNumQuestWatches()
	if type(api.questWatches) ~= "table" then
		return 0
	end
	return #api.questWatches
end
function C_QuestLog.GetQuestIDForQuestWatchIndex(index)
	if type(api.questWatches) ~= "table" then
		return nil
	end
	return api.questWatches[index]
end

function C_QuestLog.GetInfo(index)
	return api.quests[index]
end

function C_QuestLog.IsComplete(questID)
	return api.questComplete[questID] == true
end

function C_QuestLog.IsFailed(questID)
	return api.questFailed[questID] == true
end

function C_QuestLog.GetQuestObjectives(questID)
	return api.objectives[questID]
end

function C_QuestLog.GetAllCompletedQuestIDs()
	return api.completedQuestIDs
end

C_Reputation = {}
function C_Reputation.GetNumFactions()
	return #api.visible_factions()
end

function C_Reputation.GetFactionDataByIndex(index)
	return api.visible_factions()[index]
end

function C_Reputation.ExpandAllFactionHeaders()
	local i = 1
	while i <= #api.factions do
		if api.factions[i].isHeader then
			api.factions[i].isCollapsed = false
		end
		i = i + 1
	end
end

function C_Reputation.ExpandFactionHeader(index)
	local row = api.visible_factions()[index]
	if type(row) == "table" then
		row.isCollapsed = false
	end
end

function C_Reputation.CollapseFactionHeader(index)
	local row = api.visible_factions()[index]
	if type(row) == "table" then
		row.isCollapsed = true
	end
end

C_SpecializationInfo = {}
function C_SpecializationInfo.GetActiveSpecGroup()
	return api.specGroup
end

function C_SpecializationInfo.GetSpecialization()
	return api.specIndex
end

function C_SpecializationInfo.GetSpecializationInfo(index)
	if index ~= api.specIndex then
		return nil
	end
	return api.specId, api.specName
end

function C_SpecializationInfo.GetCombatConfigIDForSpecGroup(group)
	if group ~= api.specGroup then
		return nil
	end
	return api.combatConfigID
end

C_ClassTalents = {}
function C_ClassTalents.GetActiveConfigID()
	return api.activeConfigID
end

C_Traits = {}
function C_Traits.GetConfigInfo(configID)
	if configID == api.combatConfigID then
		return {
			ID = configID,
			type = 1,
			name = "Combat",
			treeIDs = { 77 },
			usesSharedActionBars = false,
		}
	end
	if configID == api.activeConfigID then
		return {
			ID = configID,
			type = 1,
			name = "Class",
			treeIDs = {},
			usesSharedActionBars = true,
		}
	end
	return nil
end

function C_Traits.GenerateImportString(configID)
	if configID == api.activeConfigID and configID ~= api.combatConfigID then
		return api.activeImport
	end
	return api.importString
end

function C_Traits.GetTreeInfo(configID, treeID)
	if configID == api.combatConfigID and treeID == 77 then
		return { ID = 77, hideSingleRankNumbers = false, titleText = "Rogue" }
	end
	return nil
end

function C_Traits.GetTreeCurrencyInfo(configID, treeID)
	if configID == api.combatConfigID and treeID == 77 then
		return {
			{ traitCurrencyID = 1, quantity = 5, maxQuantity = 21, spent = 16, spentInTree = 16 },
		}
	end
	return {}
end

function C_Traits.GetGroupDisplayInfoByTreeID(treeID)
	if treeID ~= 77 then
		return {}
	end
	return {
		{ groupID = 1, treeID = 77, skillLineID = 259, orderIndex = 1, displayName = "Assassination", icon = 10 },
		{ groupID = 2, treeID = 77, skillLineID = 260, orderIndex = 2, displayName = "Combat", icon = 11 },
		{ groupID = 3, treeID = 77, skillLineID = 261, orderIndex = 3, displayName = "Subtlety", icon = 12 },
	}
end

function C_Traits.GetGroupCurrencyInfo()
	return {
		{
			traitNodeGroupID = 2,
			currencyInfos = {
				{ traitCurrencyID = 1, quantity = 5, maxQuantity = 21, spent = 16 },
			},
		},
	}
end

function C_Traits.GetTreeNodes(treeID)
	if treeID ~= 77 then
		return {}
	end
	return { 1001, 1002 }
end

function C_Traits.GetNodeInfo(configID, nodeID)
	if configID ~= api.combatConfigID then
		return nil
	end
	return api.nodes[nodeID]
end

function C_Traits.GetEntryInfo(configID, entryID)
	if entryID ~= 900 then
		return nil
	end
	return { definitionID = 800 }
end

function C_Traits.GetDefinitionInfo(definitionID)
	if definitionID ~= 800 then
		return nil
	end
	return { spellID = 1752, overrideName = api.overrideName }
end

C_Spell = {}
function C_Spell.GetSpellName(spellID)
	return api.spellNames[spellID]
end

C_TradeSkillUI = {}
function C_TradeSkillUI.IsTradeSkillReady()
	return api.tradeSkillReady == true
end

function C_TradeSkillUI.IsNPCCrafting()
	return api.npcCrafting == true
end

function C_TradeSkillUI.IsTradeSkillLinked()
	return api.tradeSkillLinked == true
end

function C_TradeSkillUI.IsTradeSkillGuild()
	return api.tradeSkillGuild == true
end

function C_TradeSkillUI.GetBaseProfessionInfo()
	return api.profession
end

function C_TradeSkillUI.GetAllRecipeIDs()
	local ids = {}
	local i = 1
	while i <= #api.recipes do
		ids[i] = api.recipes[i].recipeID
		i = i + 1
	end
	return ids
end

function C_TradeSkillUI.GetRecipeInfo(recipeID)
	local i = 1
	while i <= #api.recipes do
		if api.recipes[i].recipeID == recipeID then
			return api.recipes[i]
		end
		i = i + 1
	end
	return nil
end

function C_TradeSkillUI.GetRecipeSchematic(recipeID)
	if type(api.recipeSchematics) ~= "table" then
		return nil
	end
	return api.recipeSchematics[recipeID]
end

function GetNumTradeSkills()
	return #api.classicTradeSkills
end

function GetTradeSkillLine()
	if api.tradeSkillLine ~= nil then
		return api.tradeSkillLine
	end
	if api.profession then
		return api.profession.professionName
	end
	return nil
end

function GetTradeSkillInfo(index)
	local row = api.classicTradeSkills[index]
	if type(row) ~= "table" then
		return nil
	end
	return row.name, row.skillType
end

function GetTradeSkillRecipeLink(index)
	local row = api.classicTradeSkills[index]
	if type(row) ~= "table" then
		return nil
	end
	return row.link
end

function GetTradeSkillItemLink(index)
	local row = api.classicTradeSkills[index]
	if type(row) ~= "table" then
		return nil
	end
	return row.itemLink
end

function GetNumCrafts()
	return #api.crafts
end

function GetCraftDisplaySkillLine()
	if api.craftSkillLine ~= nil then
		return api.craftSkillLine
	end
	return nil
end

function GetCraftInfo(index)
	local row = api.crafts[index]
	if type(row) ~= "table" then
		return nil
	end
	return row.name, row.subSpellName, row.craftType
end

function GetCraftRecipeLink(index)
	local row = api.crafts[index]
	if type(row) ~= "table" then
		return nil
	end
	return row.link
end

function GetCraftItemLink(index)
	local row = api.crafts[index]
	if type(row) ~= "table" then
		return nil
	end
	return row.itemLink
end

function api.bind_snapshot_apis()
	if C_QuestLog == nil then
		C_QuestLog = {}
	end
	C_QuestLog.GetNumQuestLogEntries = function()
		return #api.quests
	end
	C_QuestLog.GetInfo = function(index)
		return api.quests[index]
	end
	C_QuestLog.IsComplete = function(questID)
		return api.questComplete[questID] == true
	end
	C_QuestLog.IsFailed = function(questID)
		return api.questFailed[questID] == true
	end
	C_QuestLog.GetQuestObjectives = function(questID)
		return api.objectives[questID]
	end
	C_QuestLog.GetAllCompletedQuestIDs = function()
		return api.completedQuestIDs
	end
	if C_Reputation == nil then
		C_Reputation = {}
	end
	C_Reputation.ExpandAllFactionHeaders = function()
		local i = 1
		while i <= #api.factions do
			if api.factions[i].isHeader then
				api.factions[i].isCollapsed = false
			end
			i = i + 1
		end
	end
	C_Reputation.ExpandFactionHeader = function(index)
		local row = api.visible_factions()[index]
		if type(row) == "table" then
			row.isCollapsed = false
		end
	end
	C_Reputation.CollapseFactionHeader = function(index)
		local row = api.visible_factions()[index]
		if type(row) == "table" then
			row.isCollapsed = true
		end
	end
	if C_SpecializationInfo == nil then
		C_SpecializationInfo = {}
	end
	C_SpecializationInfo.GetSpecialization = function()
		return api.specIndex
	end
	C_SpecializationInfo.GetSpecializationInfo = function(index)
		if index ~= api.specIndex then
			return nil
		end
		return api.specId, api.specName
	end
	C_Spell = {}
	function C_Spell.GetSpellName(spellID)
		return api.spellNames[spellID]
	end
	C_TradeSkillUI = {}
	function C_TradeSkillUI.IsTradeSkillReady()
		return api.tradeSkillReady == true
	end
	function C_TradeSkillUI.IsNPCCrafting()
		return api.npcCrafting == true
	end
	function C_TradeSkillUI.IsTradeSkillLinked()
		return api.tradeSkillLinked == true
	end
	function C_TradeSkillUI.IsTradeSkillGuild()
		return api.tradeSkillGuild == true
	end
	function C_TradeSkillUI.GetBaseProfessionInfo()
		return api.profession
	end
	function C_TradeSkillUI.GetAllRecipeIDs()
		local ids = {}
		local i = 1
		while i <= #api.recipes do
			ids[i] = api.recipes[i].recipeID
			i = i + 1
		end
		return ids
	end
	function C_TradeSkillUI.GetRecipeInfo(recipeID)
		local i = 1
		while i <= #api.recipes do
			if api.recipes[i].recipeID == recipeID then
				return api.recipes[i]
			end
			i = i + 1
		end
		return nil
	end
	function C_TradeSkillUI.GetRecipeSchematic(recipeID)
		if type(api.recipeSchematics) ~= "table" then
			return nil
		end
		return api.recipeSchematics[recipeID]
	end
	GetNumTradeSkills = function()
		return #api.classicTradeSkills
	end
	GetTradeSkillLine = function()
		if api.tradeSkillLine ~= nil then
			return api.tradeSkillLine
		end
		if api.profession then
			return api.profession.professionName
		end
		return nil
	end
	GetTradeSkillInfo = function(index)
		local row = api.classicTradeSkills[index]
		if type(row) ~= "table" then
			return nil
		end
		return row.name, row.skillType
	end
	GetTradeSkillRecipeLink = function(index)
		local row = api.classicTradeSkills[index]
		if type(row) ~= "table" then
			return nil
		end
		return row.link
	end
	GetTradeSkillItemLink = function(index)
		local row = api.classicTradeSkills[index]
		if type(row) ~= "table" then
			return nil
		end
		return row.itemLink
	end
	GetNumCrafts = function()
		return #api.crafts
	end
	GetCraftDisplaySkillLine = function()
		if api.craftSkillLine ~= nil then
			return api.craftSkillLine
		end
		return nil
	end
	GetCraftInfo = function(index)
		local row = api.crafts[index]
		if type(row) ~= "table" then
			return nil
		end
		return row.name, row.subSpellName, row.craftType
	end
	GetCraftRecipeLink = function(index)
		local row = api.crafts[index]
		if type(row) ~= "table" then
			return nil
		end
		return row.link
	end
	GetCraftItemLink = function(index)
		local row = api.crafts[index]
		if type(row) ~= "table" then
			return nil
		end
		return row.itemLink
	end
end

local function item_id_from_link(link)
	if type(link) ~= "string" then
		return nil
	end
	return tonumber(string.match(link, "item:(%d+)"))
end

function api.install_sell_slot_deposit(amount)
	api.auctionDepositCalls = 0
	GetAuctionDeposit = function()
		api.auctionDepositCalls = api.auctionDepositCalls + 1
		if type(amount) == "number" then
			return amount
		end
		return 50
	end
end

function api.install_upgrade_api(handler)
	local listeners = {}
	ForeverLevelingBiS_API = {
		IsUpgrade = handler or function()
			return false
		end,
		OnChanged = {
			listeners = listeners,
			RegisterCallback = function(self, _, fn)
				self.listeners[#self.listeners + 1] = fn
			end,
			Fire = function(self)
				local i = 1
				while i <= #self.listeners do
					self.listeners[i]()
					i = i + 1
				end
			end,
		},
	}
end

function api.install_itemtree_api(opts)
	opts = opts or {}
	local state = {
		ready = opts.ready ~= false,
		requestCount = 0,
		readyListeners = {},
		changeListeners = {},
	}
	local mock = {
		version = opts.version ~= nil and opts.version or 1,
		demo = opts.demo or { on = false },
		_state = state,
		IsReady = function()
			return state.ready == true
		end,
		RequestData = function()
			state.requestCount = state.requestCount + 1
			if opts.requestMakesReady ~= false then
				state.ready = true
			end
			return state.ready == true
		end,
		RegisterReadyCallback = function(fn)
			state.readyListeners[#state.readyListeners + 1] = fn
			if state.ready == true and opts.fireImmediateReady == true then
				fn()
			end
			return true
		end,
		RegisterChangeCallback = function(fn)
			state.changeListeners[#state.changeListeners + 1] = fn
			return true
		end,
		GetItemFacts = function(itemId, link)
			if state.ready ~= true then
				return nil
			end
			if type(opts.getFacts) == "function" then
				return opts.getFacts(itemId, link)
			end
			if type(opts.facts) == "table" then
				return opts.facts[itemId]
			end
			return nil
		end,
		GetHeldCounts = function(itemId)
			if type(opts.getHeld) == "function" then
				return opts.getHeld(itemId)
			end
			if type(opts.held) == "table" then
				local row = opts.held[itemId]
				if type(row) == "table" then
					return row[1], row[2], row[3]
				end
			end
			return nil
		end,
		FireReady = function()
			state.ready = true
			local i = 1
			while i <= #state.readyListeners do
				state.readyListeners[i]()
				i = i + 1
			end
		end,
		FireChange = function(what, itemIds)
			local i = 1
			while i <= #state.changeListeners do
				state.changeListeners[i](what, itemIds)
				i = i + 1
			end
		end,
	}
	ItemTreeAPI = mock
	return mock
end

function api.install_journalator_api(opts)
	opts = opts or {}
	local items = opts.items or {}
	local errors = opts.errors or {}
	local state = {
		calls = {},
	}
	local function validate(fnName, callerID, itemName)
		state.calls[#state.calls + 1] = {
			fn = fnName,
			caller = callerID,
			itemName = itemName,
		}
		if type(callerID) ~= "string" or callerID == "" then
			error("Journalator ComposeError: invalid callerID")
		end
		if type(itemName) ~= "string" or itemName == "" then
			error("Journalator ComposeError: invalid itemName")
		end
		if errors[fnName] ~= nil then
			error(errors[fnName])
		end
	end
	local function lookup(fnName, field, defaultVal)
		return function(callerID, itemName)
			validate(fnName, callerID, itemName)
			local row = items[itemName]
			if type(row) == "table" and row[field] ~= nil then
				return row[field]
			end
			return defaultVal
		end
	end
	local v1 = {
		GetRealmSuccessCountByItemName = lookup("GetRealmSuccessCountByItemName", "successCount", 0),
		GetRealmFailureCountByItemName = lookup("GetRealmFailureCountByItemName", "failureCount", 0),
		GetRealmLastSoldByItemName = lookup("GetRealmLastSoldByItemName", "lastSold", nil),
		GetRealmLastBoughtByItemName = lookup("GetRealmLastBoughtByItemName", "lastBought", nil),
	}
	if opts.statistics ~= false then
		v1.GetRealmMeanSoldByItemName = lookup("GetRealmMeanSoldByItemName", "meanSold", nil)
		v1.GetRealmMinSoldByItemName = lookup("GetRealmMinSoldByItemName", "minSold", nil)
		v1.GetRealmMaxSoldByItemName = lookup("GetRealmMaxSoldByItemName", "maxSold", nil)
		v1.GetRealmMeanBoughtByItemName = lookup("GetRealmMeanBoughtByItemName", "meanBought", nil)
	end
	local mock = {
		_state = state,
		API = {
			v1 = v1,
		},
	}
	if opts.state ~= nil then
		mock.State = opts.state
	elseif opts.logs ~= nil then
		mock.State = {
			Logs = opts.logs,
		}
	end
	if opts.archiving ~= nil then
		mock.Archiving = opts.archiving
	elseif type(opts.getRange) == "function" then
		mock.Archiving = {
			GetRange = opts.getRange,
		}
	end
	if opts.installGlobal ~= false then
		Journalator = mock
	end
	return mock
end

function api.fire_journalator_logs_updated()
	api.fire_auctionator("journalator_logs_updated")
end

function api.install_auctionator()
	api.auctionatorListeners = {}
	Auctionator = {
		API = {
			v1 = {
				GetAuctionPriceByItemID = function(caller, itemID)
					if caller ~= "Huck" then
						error("bad caller")
					end
					return api.auctionPrices[itemID]
				end,
				GetAuctionAgeByItemID = function(caller, itemID)
					if caller ~= "Huck" then
						error("bad caller")
					end
					return api.auctionAges[itemID]
				end,
				GetAuctionPriceByItemLink = function(caller, link)
					if caller ~= "Huck" then
						error("bad caller")
					end
					return api.auctionPrices[item_id_from_link(link)]
				end,
				GetAuctionAgeByItemLink = function(caller, link)
					if caller ~= "Huck" then
						error("bad caller")
					end
					return api.auctionAges[item_id_from_link(link)]
				end,
				GetVendorPriceByItemID = function(caller, itemID)
					if caller ~= "Huck" then
						error("bad caller")
					end
					return api.vendorPrices[itemID]
				end,
				GetVendorPriceByItemLink = function(caller, link)
					if caller ~= "Huck" then
						error("bad caller")
					end
					return api.vendorPrices[item_id_from_link(link)]
				end,
				ConvertToSearchString = function(caller, term)
					api.auctionatorCalls.convert[#api.auctionatorCalls.convert + 1] = {
						caller = caller,
						term = term,
					}
					if caller ~= "Huck" then
						error("bad caller")
					end
					if type(term) ~= "table" or type(term.searchString) ~= "string" or term.searchString == "" then
						error("Invalid search term")
					end
					return term.searchString
				end,
				GetShoppingListItems = function(caller, name)
					api.auctionatorCalls.get[#api.auctionatorCalls.get + 1] = {
						caller = caller,
						name = name,
					}
					if api.shoppingListGetError ~= nil then
						error(api.shoppingListGetError)
					end
					local list = api.shoppingLists[name]
					if list == nil then
						error("List does not exist")
					end
					return list
				end,
				CreateShoppingList = function(caller, name, searchStrings)
					api.auctionatorCalls.create[#api.auctionatorCalls.create + 1] = {
						caller = caller,
						name = name,
						searchStrings = searchStrings,
					}
					if api.shoppingListCreateError ~= nil then
						error(api.shoppingListCreateError)
					end
					api.shoppingLists[name] = searchStrings
				end,
				MultiSearch = function()
					api.auctionatorCalls.search = (api.auctionatorCalls.search or 0) + 1
					error("MultiSearch must not be called")
				end,
				MultiSearchExact = function()
					api.auctionatorCalls.search = (api.auctionatorCalls.search or 0) + 1
					error("MultiSearchExact must not be called")
				end,
				MultiSearchAdvanced = function()
					api.auctionatorCalls.search = (api.auctionatorCalls.search or 0) + 1
					error("MultiSearchAdvanced must not be called")
				end,
			},
		},
		FullScan = {
			Events = {
				ScanComplete = "full_scan_complete",
			},
		},
		EventBus = {
			Register = function(_, listener, events)
				api.auctionatorListeners[#api.auctionatorListeners + 1] = {
					listener = listener,
					events = events,
				}
			end,
		},
	}
	api.shoppingLists = {}
	api.shoppingListGetError = nil
	api.shoppingListCreateError = nil
	api.auctionatorCalls = {
		create = {},
		convert = {},
		get = {},
		search = 0,
		scan = 0,
		sellSlot = 0,
	}
end

function api.fire_item_tooltip(tooltip, data)
	if type(TooltipDataProcessor) ~= "table" or type(TooltipDataProcessor.calls) ~= "table" then
		return false
	end
	local payload = data
	if payload == nil and type(tooltip) == "table" then
		payload = tooltip.data
	end
	local itemType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
	local i = 1
	while i <= #TooltipDataProcessor.calls do
		local row = TooltipDataProcessor.calls[i]
		if row.dataType == itemType and type(row.fn) == "function" then
			row.fn(tooltip, payload)
		end
		i = i + 1
	end
	return true
end

function api.fire_tooltip_set_item(tooltip)
	if type(tooltip) ~= "table" or type(tooltip.scripts) ~= "table" then
		return false
	end
	local fn = tooltip.scripts.OnTooltipSetItem
	if type(fn) ~= "function" then
		return false
	end
	fn(tooltip)
	return true
end

function api.make_bag_button(parent, bag, slot, shown)
	local btn = CreateFrame("Button", nil, parent)
	btn.bagID = bag
	btn:SetID(slot)
	function btn:GetBagID()
		return self.bagID
	end
	if shown == false then
		btn:Hide()
	end
	return btn
end

function api.fire_auctionator(eventName)
	local i = 1
	while i <= #api.auctionatorListeners do
		local row = api.auctionatorListeners[i]
		local events = row.events
		local hit = false
		if type(events) == "table" then
			local e = 1
			while e <= #events do
				if events[e] == eventName then
					hit = true
					break
				end
				e = e + 1
			end
		end
		if hit and type(row.listener) == "table" then
			local recv = row.listener.ReceiveEvent
			if type(recv) == "function" then
				recv(row.listener, eventName)
			end
		end
		i = i + 1
	end
end

function api.pair_item_iterator(buttons)
	return function(state, k)
		local i = 1
		if type(k) == "number" then
			i = k + 1
		end
		local btn = state[i]
		if btn == nil then
			return nil
		end
		return i, btn
	end, buttons, nil
end

function api.single_item_iterator(buttons)
	return function(state, k)
		local i = 1
		if type(k) == "table" then
			local n = 1
			while n <= #state do
				if state[n] == k then
					i = n + 1
					break
				end
				n = n + 1
			end
		end
		local btn = state[i]
		if btn == nil then
			return nil
		end
		return btn
	end, buttons, nil
end

api.reset()

return api
