local ADDON_NAME = "Huck"
local ADDON_VERSION = "1.1.1"
local SCHEMA_VERSION = 1
local MAX_HISTORY = 8
local MAX_NODES = 200
local MAX_RECIPES = 500
local MAX_COMPLETED_QUESTS = 4000
local MAX_FACTIONS = 400
local MAX_PRICE_ITEMS = 250
local PRICE_CALLER = ADDON_NAME
local PLAYER = "player"
local ZONE_SETTLE = 1.0
local ZONE_DELAY = 0.35
local BANK_OPEN_DELAY = 0.25
local BANK_CHANGED_DELAY = 1.5
local TRADE_SKILL_OPEN_DELAY = 0.25

HuckCapture._profession = {
	kind = nil,
	expectedName = nil,
	expectedId = nil,
	craftOpen = false,
}

local EQUIP_SLOT_NAMES = {
	"AMMOSLOT",
	"HEADSLOT",
	"NECKSLOT",
	"SHOULDERSLOT",
	"SHIRTSLOT",
	"CHESTSLOT",
	"WAISTSLOT",
	"LEGSSLOT",
	"FEETSLOT",
	"WRISTSLOT",
	"HANDSSLOT",
	"FINGER0SLOT",
	"FINGER1SLOT",
	"TRINKET0SLOT",
	"TRINKET1SLOT",
	"BACKSLOT",
	"MAINHANDSLOT",
	"SECONDARYHANDSLOT",
	"RANGEDSLOT",
	"TABARDSLOT",
}

local BANK_BAG_INDEX_NAMES = {
	"Characterbanktab",
	"CharacterBankTab_1",
	"CharacterBankTab_2",
	"CharacterBankTab_3",
	"CharacterBankTab_4",
	"CharacterBankTab_5",
	"CharacterBankTab_6",
	"CharacterBankTab_7",
	"CharacterBankTab_8",
	"CharacterBankTab_9",
	"Bank",
	"Bankbag",
	"BankBag_1",
	"BankBag_2",
	"BankBag_3",
	"BankBag_4",
	"BankBag_5",
	"BankBag_6",
	"BankBag_7",
}

local CHAR_BAG_INDEX_NAMES = {
	"Backpack",
	"Bag_1",
	"Bag_2",
	"Bag_3",
	"Bag_4",
	"ReagentBag",
}

local ITEM_FIELDS = {
	"bag",
	"bagName",
	"slot",
	"itemId",
	"count",
	"quality",
	"link",
	"bound",
	"itemLevel",
	"classID",
	"subclassID",
	"inventoryType",
	"requiredSkill",
	"ready",
	"failed",
	"failReason",
	"bindType",
}
local RECIPE_FIELDS = { "recipeId", "spellId", "name", "profession", "professionId" }
local CURRENCY_FIELDS = { "traitCurrencyID", "quantity", "maxQuantity", "spent", "spentInTree" }
local DISPLAY_FIELDS = { "groupID", "treeID", "skillLineID", "orderIndex", "displayName", "icon" }
local CONFIG_FIELDS = { "ID", "type", "name", "usesSharedActionBars" }
local TREE_INFO_FIELDS = { "ID", "hideSingleRankNumbers", "cannotRefund", "rootNodeID", "uiTextureKit", "titleText" }

local function SafeCall(fn, ...)
	if type(fn) ~= "function" then
		return
	end
	local packed = { pcall(fn, ...) }
	if not packed[1] then
		return
	end
	return packed[2], packed[3], packed[4], packed[5], packed[6], packed[7], packed[8]
end

local function SafeCallOk(fn, ...)
	if type(fn) ~= "function" then
		return false
	end
	local packed = { pcall(fn, ...) }
	if not packed[1] then
		return false
	end
	return true, packed[2], packed[3], packed[4], packed[5], packed[6], packed[7]
end

local function ReadGlobal(name)
	local ok, value = pcall(function()
		return _G[name]
	end)
	if not ok then
		return nil
	end
	return value
end

local function EnumField(enumTable, name)
	if type(enumTable) ~= "table" then
		return nil
	end
	local ok, value = pcall(function()
		return enumTable[name]
	end)
	if ok then
		return value
	end
	return nil
end

local function Put(dest, key, value)
	if value ~= nil then
		dest[key] = value
	end
end

local function IsTrue(value)
	return HuckIdentity.StoreValue(value) == true
end

local function ArrayKeys(tbl)
	local keys = {}
	for key in pairs(tbl) do
		if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then
			return nil
		end
		keys[#keys + 1] = key
	end
	return keys
end

local function PackArray(src)
	if type(src) ~= "table" then
		return src
	end
	local keys = ArrayKeys(src)
	if keys == nil then
		local out = {}
		for key, value in pairs(src) do
			if type(value) == "table" then
				out[key] = PackArray(value)
			else
				out[key] = value
			end
		end
		return out
	end
	if #keys > 1 then
		table.sort(keys)
	end
	local out = {}
	local i = 1
	while i <= #keys do
		local value = src[keys[i]]
		if type(value) == "table" then
			out[i] = PackArray(value)
		else
			out[i] = value
		end
		i = i + 1
	end
	return out
end

local function CopyLeaves(source, fields)
	if type(source) ~= "table" or not HuckIdentity.CanAccessTable(source) then
		return nil
	end
	local out = {}
	local any = false
	local ok = pcall(function()
		local i = 1
		while i <= #fields do
			local key = fields[i]
			local stored = HuckIdentity.StoreValue(source[key])
			if stored ~= nil then
				out[key] = stored
				any = true
			end
			i = i + 1
		end
	end)
	if not ok or not any then
		return nil
	end
	return out
end

local function CopyNumberList(list)
	if type(list) ~= "table" or not HuckIdentity.CanAccessTable(list) then
		return nil
	end
	list = PackArray(list)
	local out = {}
	local i = 1
	while i <= #list do
		local stored = HuckIdentity.StoreValue(list[i])
		if type(stored) == "number" then
			out[#out + 1] = stored
		end
		i = i + 1
	end
	return out
end

local function CopyConfigInfo(info)
	local out = CopyLeaves(info, CONFIG_FIELDS)
	if type(info) ~= "table" or not HuckIdentity.CanAccessTable(info) then
		return out
	end
	local treeIDs
	local ok = pcall(function()
		treeIDs = CopyNumberList(info.treeIDs)
	end)
	if ok and type(treeIDs) == "table" and #treeIDs > 0 then
		if out == nil then
			out = {}
		end
		out.treeIDs = treeIDs
	end
	return out
end

local function CopyCurrencyRows(list)
	local out = {}
	if type(list) ~= "table" or not HuckIdentity.CanAccessTable(list) then
		return out
	end
	local i = 1
	while i <= #list do
		local row = CopyLeaves(list[i], CURRENCY_FIELDS)
		if row then
			out[#out + 1] = row
		end
		i = i + 1
	end
	return out
end

local function CopyDisplay(list)
	local out = {}
	if type(list) ~= "table" or not HuckIdentity.CanAccessTable(list) then
		return out
	end
	local i = 1
	while i <= #list do
		local row = CopyLeaves(list[i], DISPLAY_FIELDS)
		if row then
			out[#out + 1] = row
		end
		i = i + 1
	end
	return out
end

local function CopyGroupCurrency(list)
	local out = {}
	if type(list) ~= "table" or not HuckIdentity.CanAccessTable(list) then
		return out
	end
	local i = 1
	while i <= #list do
		local row = list[i]
		if type(row) == "table" and HuckIdentity.CanAccessTable(row) then
			local copied = CopyLeaves(row, { "traitNodeGroupID" }) or {}
			local infos = CopyCurrencyRows(row.currencyInfos)
			if #infos > 0 then
				copied.currencyInfos = infos
			end
			if copied.traitNodeGroupID ~= nil or copied.currencyInfos ~= nil then
				out[#out + 1] = copied
			end
		end
		i = i + 1
	end
	return out
end

local function GroupsFrom(display, groupCurrency)
	local groups = {}
	local byId = {}
	local i = 1
	while i <= #groupCurrency do
		local row = groupCurrency[i]
		if type(row) == "table" and row.traitNodeGroupID ~= nil and type(row.currencyInfos) == "table" then
			byId[row.traitNodeGroupID] = row.currencyInfos
		end
		i = i + 1
	end
	i = 1
	while i <= #display do
		local src = display[i]
		local group = CopyLeaves(src, DISPLAY_FIELDS)
		if group then
			local infos = byId[src.groupID]
			if type(infos) == "table" and #infos > 0 then
				group.currencyInfos = CopyCurrencyRows(infos)
			end
			groups[#groups + 1] = group
		end
		i = i + 1
	end
	return groups
end

local function CopyItem(item)
	if type(item) ~= "table" then
		return nil
	end
	local out = {}
	local i = 1
	while i <= #ITEM_FIELDS do
		local key = ITEM_FIELDS[i]
		local value = item[key]
		if type(value) == "number" or type(value) == "string" or type(value) == "boolean" then
			out[key] = value
		end
		i = i + 1
	end
	return out
end

local function CopyItems(items)
	local out = {}
	if type(items) ~= "table" then
		return out
	end
	items = PackArray(items)
	local i = 1
	while i <= #items do
		local row = CopyItem(items[i])
		if row then
			out[#out + 1] = row
		end
		i = i + 1
	end
	return out
end

local function CopySlotCounts(counts)
	local out = {}
	if type(counts) ~= "table" then
		return out
	end
	for name, row in pairs(counts) do
		if type(name) == "string" and type(row) == "table" and type(row.bag) == "number" then
			out[name] = { bag = row.bag, numSlots = row.numSlots }
		end
	end
	return out
end

local function CopyIdList(list)
	local out = {}
	if type(list) ~= "table" then
		return out
	end
	list = PackArray(list)
	local i = 1
	while i <= #list do
		if type(list[i]) == "number" then
			out[#out + 1] = list[i]
		end
		i = i + 1
	end
	return out
end

local function CopyRecipe(row)
	if type(row) ~= "table" then
		return nil
	end
	local out = {}
	local i = 1
	while i <= #RECIPE_FIELDS do
		local key = RECIPE_FIELDS[i]
		local value = row[key]
		if type(value) == "number" or type(value) == "string" then
			out[key] = value
		end
		i = i + 1
	end
	if out.recipeId == nil and out.spellId == nil then
		return nil
	end
	return out
end

local function CopyRecipes(items)
	local out = {}
	if type(items) ~= "table" then
		return out
	end
	items = PackArray(items)
	local i = 1
	while i <= #items do
		local row = CopyRecipe(items[i])
		if row then
			out[#out + 1] = row
		end
		i = i + 1
	end
	return out
end

local function CapNumberList(list, maxCount)
	local total = 0
	if type(list) == "table" then
		total = #list
	end
	if type(maxCount) ~= "number" or type(list) ~= "table" or total <= maxCount then
		return list, total, false
	end
	local out = {}
	local i = 1
	while i <= maxCount do
		out[i] = list[i]
		i = i + 1
	end
	return out, total, true
end

local function AppendList(dest, src)
	if type(src) ~= "table" then
		return
	end
	local i = 1
	while i <= #src do
		dest[#dest + 1] = src[i]
		i = i + 1
	end
end

local function ReadContainer(bagIndex, bagName, items, counts)
	if bagIndex == nil or not (C_Container and C_Container.GetContainerNumSlots) then
		return false
	end
	local numSlots = HuckIdentity.StoreValue(SafeCall(C_Container.GetContainerNumSlots, bagIndex))
	if type(numSlots) ~= "number" then
		return false
	end
	counts[bagName] = { bag = HuckIdentity.StoreValue(bagIndex), numSlots = numSlots }
	if numSlots <= 0 or not C_Container.GetContainerItemInfo then
		return true
	end
	local slot = 1
	while slot <= numSlots do
		local info = SafeCall(C_Container.GetContainerItemInfo, bagIndex, slot)
		if type(info) == "table" and HuckIdentity.CanAccessTable(info) then
			local itemID = HuckIdentity.StoreValue(info.itemID)
			if itemID ~= nil then
				local row = {
					bag = HuckIdentity.StoreValue(bagIndex),
					bagName = bagName,
					slot = slot,
				}
				Put(row, "itemId", itemID)
				Put(row, "count", HuckIdentity.StoreValue(info.stackCount))
				Put(row, "quality", HuckIdentity.StoreValue(info.quality))
				Put(row, "link", HuckIdentity.StoreValue(info.hyperlink))
				Put(row, "bound", HuckIdentity.StoreValue(info.isBound))
				if HuckItemMetadata ~= nil then
					HuckItemMetadata.Fill(row, { bag = bagIndex, slot = slot })
				end
				items[#items + 1] = row
			end
		end
		slot = slot + 1
	end
	return true
end

local function RuleActive(enumName)
	if not (C_GameRules and C_GameRules.IsGameRuleActive) then
		return nil
	end
	local rule = EnumField(Enum and Enum.GameRule, enumName)
	if rule == nil then
		return nil
	end
	local stored = HuckIdentity.StoreValue(SafeCall(C_GameRules.IsGameRuleActive, rule))
	if stored == true then
		return true
	end
	if stored == false then
		return false
	end
	return nil
end

local function CollectRuleset()
	if not (C_GameRules and C_GameRules.IsGameRuleActive and Enum and Enum.GameRule) then
		return nil
	end
	local pvp = RuleActive("PvPRuleset")
	local rp = RuleActive("RPRuleset")
	local hardcore = RuleActive("HardcoreRuleset")
	if pvp == true then
		return "pvp"
	end
	if rp == true then
		return "rp"
	end
	if hardcore == true then
		return "hardcore"
	end
	if pvp == false or rp == false or hardcore == false then
		return "pve"
	end
	return nil
end

local function CollectClient()
	local client = {}
	local serverTime = HuckIdentity.StoreValue(SafeCall(GetServerTime))
	local capturedAt
	if type(serverTime) == "number" and type(date) == "function" then
		capturedAt = HuckIdentity.StoreValue(SafeCall(date, "!%Y-%m-%dT%H:%M:%SZ", serverTime))
	end
	if type(GetBuildInfo) == "function" then
		local version, build, buildDate, interfaceVersion = SafeCall(GetBuildInfo)
		Put(client, "version", HuckIdentity.StoreValue(version))
		Put(client, "build", HuckIdentity.StoreValue(build))
		Put(client, "buildDate", HuckIdentity.StoreValue(buildDate))
		Put(client, "interface", HuckIdentity.StoreValue(interfaceVersion))
	end
	Put(client, "projectId", HuckIdentity.StoreValue(ReadGlobal("WOW_PROJECT_ID")))
	Put(client, "camelotConstant", HuckIdentity.StoreValue(ReadGlobal("WOW_PROJECT_CAMELOT")))
	local isCamelot = false
	local ok, same = pcall(function()
		return WOW_PROJECT_ID == (WOW_PROJECT_CAMELOT or 18)
	end)
	if ok and same == true then
		isCamelot = true
	end
	client.isCamelot = isCamelot
	Put(client, "ruleset", CollectRuleset())
	return client, capturedAt, serverTime
end

local function CollectCharacter()
	local character = {}
	local name, unitRealm = SafeCall(UnitName, PLAYER)
	Put(character, "name", HuckIdentity.StoreValue(name))
	Put(character, "unitRealm", HuckIdentity.StoreValue(unitRealm))
	Put(character, "realm", HuckIdentity.StoreValue(SafeCall(GetRealmName)))
	Put(character, "normalizedRealm", HuckIdentity.StoreValue(SafeCall(GetNormalizedRealmName)))
	if HuckIdentity ~= nil and HuckIdentity.ApplyRealmFallback ~= nil then
		HuckIdentity.ApplyRealmFallback(character)
	end
	Put(character, "level", HuckIdentity.StoreValue(SafeCall(UnitLevel, PLAYER)))
	Put(character, "xp", HuckIdentity.StoreValue(SafeCall(UnitXP, PLAYER)))
	Put(character, "xpMax", HuckIdentity.StoreValue(SafeCall(UnitXPMax, PLAYER)))
	Put(character, "restedXp", HuckIdentity.StoreValue(SafeCall(GetXPExhaustion)))
	local raceName, raceFile, raceID = SafeCall(UnitRace, PLAYER)
	Put(character, "race", HuckIdentity.StoreValue(raceName))
	Put(character, "raceFile", HuckIdentity.StoreValue(raceFile))
	Put(character, "raceID", HuckIdentity.StoreValue(raceID))
	local className, classFile, classID = SafeCall(UnitClass, PLAYER)
	Put(character, "className", HuckIdentity.StoreValue(className))
	Put(character, "class", HuckIdentity.StoreValue(classFile))
	Put(character, "classID", HuckIdentity.StoreValue(classID))
	Put(character, "money", HuckIdentity.StoreValue(SafeCall(GetMoney)))
	return character
end

local function ReadXY(position)
	if position == nil or HuckIdentity.IsSecret(position) or not HuckIdentity.CanAccess(position) then
		return nil, nil
	end
	if type(position) == "table" and HuckIdentity.CanAccessTable(position) then
		local x = HuckIdentity.StoreValue(position.x)
		local y = HuckIdentity.StoreValue(position.y)
		if x ~= nil or y ~= nil then
			return x, y
		end
	end
	if type(position) == "table" or type(position) == "userdata" then
		local ok, x, y = pcall(function()
			return position:GetXY()
		end)
		if ok then
			return HuckIdentity.StoreValue(x), HuckIdentity.StoreValue(y)
		end
	end
	return nil, nil
end

local function CollectLocation()
	local location = {}
	Put(location, "zone", HuckIdentity.StoreValue(SafeCall(GetRealZoneText)))
	Put(location, "subzone", HuckIdentity.StoreValue(SafeCall(GetSubZoneText)))
	local inInstance, instanceType = SafeCall(IsInInstance)
	local storedInstance = HuckIdentity.StoreValue(inInstance)
	if storedInstance ~= nil then
		location.inInstance = storedInstance
	end
	Put(location, "instanceType", HuckIdentity.StoreValue(instanceType))
	local mapID
	if C_Map and C_Map.GetBestMapForUnit then
		mapID = HuckIdentity.StoreValue(SafeCall(C_Map.GetBestMapForUnit, PLAYER))
	end
	Put(location, "uiMapId", mapID)
	if mapID ~= nil and C_Map and C_Map.GetMapInfo then
		local info = SafeCall(C_Map.GetMapInfo, mapID)
		if type(info) == "table" and HuckIdentity.CanAccessTable(info) then
			Put(location, "mapName", HuckIdentity.StoreValue(info.name))
		end
	end
	if mapID ~= nil and C_Map and C_Map.GetPlayerMapPosition then
		local position = SafeCall(C_Map.GetPlayerMapPosition, mapID, PLAYER)
		local x, y = ReadXY(position)
		Put(location, "x", x)
		Put(location, "y", y)
	end
	return location
end

local function ItemLocationFromEquipmentSlot(slot)
	if type(slot) ~= "number" then
		return nil
	end
	local create = ItemLocation and ItemLocation.CreateFromEquipmentSlot
	if type(create) ~= "function" then
		return nil
	end
	local loc = SafeCall(create, ItemLocation, slot)
	if type(loc) == "table" then
		return loc
	end
	return nil
end

local function ReadEquipmentBound(slot)
	if not (C_Item and C_Item.IsBound) then
		return nil
	end
	local loc = ItemLocationFromEquipmentSlot(slot)
	if loc == nil then
		return nil
	end
	return HuckIdentity.StoreValue(SafeCall(C_Item.IsBound, loc))
end

local function AddEquip(list, seen, slot, slotName, link)
	local storedSlot = HuckIdentity.StoreValue(slot)
	if storedSlot == nil or seen[storedSlot] then
		return
	end
	seen[storedSlot] = true
	local item = { slot = storedSlot }
	Put(item, "slotName", HuckIdentity.StoreValue(slotName))
	local storedLink = HuckIdentity.StoreValue(link)
	Put(item, "link", storedLink)
	if storedLink ~= nil and C_Item and C_Item.GetItemInfoInstant then
		Put(item, "itemId", HuckIdentity.StoreValue(SafeCall(C_Item.GetItemInfoInstant, storedLink)))
	end
	Put(item, "bound", ReadEquipmentBound(storedSlot))
	if HuckItemMetadata ~= nil then
		HuckItemMetadata.Fill(item, { equipmentSlot = storedSlot })
	end
	list[#list + 1] = item
end

local function CollectEquipment()
	local list = {}
	local seen = {}
	if type(GetInventoryItemLink) ~= "function" then
		return PackArray(list), false
	end
	local covered = true
	if type(GetInventorySlotInfo) == "function" then
		local i = 1
		while i <= #EQUIP_SLOT_NAMES do
			local slotName = EQUIP_SLOT_NAMES[i]
			local slot = SafeCall(GetInventorySlotInfo, slotName)
			if slot ~= nil then
				local ok, link = SafeCallOk(GetInventoryItemLink, PLAYER, slot)
				if ok then
					AddEquip(list, seen, slot, slotName, link)
				else
					covered = false
				end
			end
			i = i + 1
		end
	end
	local firstSlot = HuckIdentity.StoreValue(ReadGlobal("INVSLOT_FIRST_EQUIPPED"))
	local lastSlot = HuckIdentity.StoreValue(ReadGlobal("INVSLOT_LAST_EQUIPPED"))
	if type(firstSlot) ~= "number" then
		firstSlot = 1
	end
	if type(lastSlot) ~= "number" then
		lastSlot = 19
	end
	local slot = firstSlot
	while slot <= lastSlot do
		if not seen[slot] then
			local ok, link = SafeCallOk(GetInventoryItemLink, PLAYER, slot)
			if ok then
				if link then
					AddEquip(list, seen, slot, nil, link)
				end
			else
				covered = false
			end
		end
		slot = slot + 1
	end
	return PackArray(list), covered
end

local function CollectBags()
	local items = {}
	local counts = {}
	local usedEnum = false
	local enumerated = false
	local i = 1
	while i <= #CHAR_BAG_INDEX_NAMES do
		local name = CHAR_BAG_INDEX_NAMES[i]
		local bagIndex = EnumField(Enum and Enum.BagIndex, name)
		if bagIndex ~= nil then
			usedEnum = true
			if ReadContainer(bagIndex, name, items, counts) then
				enumerated = true
			end
		end
		i = i + 1
	end
	if not usedEnum then
		local bag = 0
		while bag <= 4 do
			if ReadContainer(bag, "bag" .. bag, items, counts) then
				enumerated = true
			end
			bag = bag + 1
		end
	end
	-- A character always has a backpack. When every container reports zero slots
	-- (seen at logout), the read failed; it is not an empty inventory.
	local totalSlots = 0
	for _, entry in pairs(counts) do
		if type(entry) == "table" and type(entry.numSlots) == "number" and entry.numSlots > 0 then
			totalSlots = totalSlots + entry.numSlots
		end
	end
	if totalSlots <= 0 then
		enumerated = false
	end
	return { items = items, bagSlotCounts = counts, enumerated = enumerated }
end

local function ReadPurchasedTabIDs()
	local function copyIndices(list)
		if type(list) ~= "table" or not HuckIdentity.CanAccessTable(list) then
			return nil
		end
		local out = {}
		local valid = false
		local ok = pcall(function()
			local n = #list
			local i = 1
			while i <= n do
				local stored = HuckIdentity.StoreValue(list[i])
				if type(stored) ~= "number" then
					return
				end
				out[i] = stored
				i = i + 1
			end
			for key in pairs(list) do
				if type(key) ~= "number" or key < 1 or key > n or key % 1 ~= 0 then
					return
				end
			end
			valid = true
		end)
		if not ok or not valid then
			return nil
		end
		return out
	end
	local bankType = EnumField(Enum and Enum.BankType, "Character")
	if not (C_Bank and C_Bank.FetchPurchasedBankTabIDs) or bankType == nil then
		return nil
	end
	local ok, value = SafeCallOk(C_Bank.FetchPurchasedBankTabIDs, bankType)
	if not ok then
		return nil
	end
	return copyIndices(value)
end

local function ReadCanView()
	local bankType = EnumField(Enum and Enum.BankType, "Character")
	if not (C_Bank and C_Bank.CanViewBank) or bankType == nil then
		return nil
	end
	return HuckIdentity.StoreValue(SafeCall(C_Bank.CanViewBank, bankType))
end

local function ScanBankBags(tabIDs)
	local function uniqueIndices(list)
		local out = {}
		local seen = {}
		local i = 1
		while i <= #list do
			local bagIndex = list[i]
			if seen[bagIndex] ~= true then
				seen[bagIndex] = true
				out[#out + 1] = bagIndex
			end
			i = i + 1
		end
		return out
	end
	local function appendItem(items, bagIndex, bagName, slot, info)
		local itemID = HuckIdentity.StoreValue(info.itemID)
		if itemID == nil then
			return false
		end
		local row = {
			bag = HuckIdentity.StoreValue(bagIndex),
			bagName = bagName,
			slot = slot,
		}
		Put(row, "itemId", itemID)
		Put(row, "count", HuckIdentity.StoreValue(info.stackCount))
		Put(row, "quality", HuckIdentity.StoreValue(info.quality))
		Put(row, "link", HuckIdentity.StoreValue(info.hyperlink))
		Put(row, "bound", HuckIdentity.StoreValue(info.isBound))
		if HuckItemMetadata ~= nil then
			HuckItemMetadata.Fill(row, { bag = bagIndex, slot = slot })
		end
		items[#items + 1] = row
		return true
	end
	local function readContainer(bagIndex, bagName, required)
		local items = {}
		local counts = {}
		if bagIndex == nil or not (C_Container and C_Container.GetContainerNumSlots) then
			return false
		end
		local ok, rawSlots = SafeCallOk(C_Container.GetContainerNumSlots, bagIndex)
		if not ok then
			return false
		end
		local numSlots = HuckIdentity.StoreValue(rawSlots)
		if type(numSlots) ~= "number" or numSlots % 1 ~= 0 then
			return false
		end
		if required then
			if numSlots <= 0 then
				return false
			end
		elseif numSlots < 0 then
			return false
		end
		if numSlots > 0 and not (C_Container and C_Container.GetContainerItemInfo) then
			return false
		end
		local slot = 1
		while slot <= numSlots do
			local slotOk, info = SafeCallOk(C_Container.GetContainerItemInfo, bagIndex, slot)
			if not slotOk then
				return false
			end
			if info == nil then
				if HuckIdentity.IsSecret(info) or not HuckIdentity.CanAccess(info) then
					return false
				end
			elseif type(info) ~= "table" or not HuckIdentity.CanAccessTable(info) then
				return false
			elseif not appendItem(items, bagIndex, bagName, slot, info) then
				return false
			end
			slot = slot + 1
		end
		counts[bagName] = { bag = HuckIdentity.StoreValue(bagIndex), numSlots = numSlots }
		return true, items, counts
	end
	local items = {}
	local counts = {}
	local scanned = {}
	local unique = uniqueIndices(tabIDs)
	local i = 1
	while i <= #unique do
		local bagIndex = unique[i]
		scanned[bagIndex] = true
		local ok, bagItems, bagCounts = readContainer(bagIndex, "purchasedTab" .. i, true)
		if not ok then
			return nil
		end
		AppendList(items, bagItems)
		if type(bagCounts) == "table" then
			for bagName, row in pairs(bagCounts) do
				counts[bagName] = row
			end
		end
		i = i + 1
	end
	local n = 1
	while n <= #BANK_BAG_INDEX_NAMES do
		local name = BANK_BAG_INDEX_NAMES[n]
		local bagIndex = EnumField(Enum and Enum.BagIndex, name)
		if type(bagIndex) == "number" and scanned[bagIndex] ~= true then
			scanned[bagIndex] = true
			local ok, bagItems, bagCounts = readContainer(bagIndex, name, false)
			if ok then
				AppendList(items, bagItems)
				if type(bagCounts) == "table" then
					for bagName, row in pairs(bagCounts) do
						counts[bagName] = row
					end
				end
			end
		end
		n = n + 1
	end
	return items, counts
end

local function CacheMatches(cache, character)
	return HuckIdentity.Same(cache, character)
end

local function CollectBank(bankIsOpen, character, capturedAt, serverTime)
	local function purchasedCount()
		local bankType = EnumField(Enum and Enum.BankType, "Character")
		if not (C_Bank and C_Bank.FetchNumPurchasedBankTabs) or bankType == nil then
			return nil
		end
		local ok, value = SafeCallOk(C_Bank.FetchNumPurchasedBankTabs, bankType)
		if not ok then
			return nil
		end
		return HuckIdentity.StoreValue(value)
	end
	local bank = {
		scanned = false,
		fromCache = false,
		openAtScan = false,
		items = {},
		bagSlotCounts = {},
	}
	local canView = ReadCanView()
	if canView ~= nil then
		bank.canView = canView
	end
	local shouldScan = canView ~= false and (bankIsOpen == true or canView == true)
	if shouldScan then
		local tabIDs = ReadPurchasedTabIDs()
		local complete = type(tabIDs) == "table" and (#tabIDs > 0 or purchasedCount() == 0)
		if complete then
			local items, counts = ScanBankBags(tabIDs)
			if items ~= nil then
				bank.scanned = true
				bank.openAtScan = bankIsOpen == true
				bank.purchasedTabIDs = CopyIdList(tabIDs)
				bank.cachedAt = capturedAt
				bank.cachedServerTime = serverTime
				bank.items = CopyItems(items)
				bank.bagSlotCounts = CopySlotCounts(counts)
				local cache = {
					name = character.name,
					realm = character.realm,
					cachedAt = capturedAt,
					cachedServerTime = serverTime,
					purchasedTabIDs = CopyIdList(tabIDs),
					items = CopyItems(items),
					bagSlotCounts = CopySlotCounts(counts),
				}
				return bank, cache
			end
		end
	end
	bank.scanned = false
	bank.openAtScan = false
	local cache = HuckDB and HuckDB.bankCache
	if CacheMatches(cache, character) then
		bank.fromCache = true
		bank.cachedAt = cache.cachedAt
		bank.cachedServerTime = cache.cachedServerTime
		bank.purchasedTabIDs = CopyIdList(cache.purchasedTabIDs)
		bank.items = CopyItems(cache.items)
		bank.bagSlotCounts = CopySlotCounts(cache.bagSlotCounts)
	end
	return bank
end

local function TradeSkillIsPlayerCraft()
	if not C_TradeSkillUI then
		return true
	end
	if C_TradeSkillUI.IsNPCCrafting then
		if HuckIdentity.StoreValue(SafeCall(C_TradeSkillUI.IsNPCCrafting)) == true then
			return false
		end
	end
	if C_TradeSkillUI.IsTradeSkillLinked then
		if HuckIdentity.StoreValue(SafeCall(C_TradeSkillUI.IsTradeSkillLinked)) == true then
			return false
		end
	end
	if C_TradeSkillUI.IsTradeSkillGuild then
		if HuckIdentity.StoreValue(SafeCall(C_TradeSkillUI.IsTradeSkillGuild)) == true then
			return false
		end
	end
	return true
end

local function TradeSkillIsOpen(forceOpen)
	if C_TradeSkillUI and C_TradeSkillUI.IsTradeSkillReady then
		if HuckIdentity.StoreValue(SafeCall(C_TradeSkillUI.IsTradeSkillReady)) == true then
			return TradeSkillIsPlayerCraft()
		end
	end
	if type(GetNumTradeSkills) == "function" then
		local num = HuckIdentity.StoreValue(SafeCall(GetNumTradeSkills))
		if type(num) == "number" and num > 0 then
			return true
		end
	end
	if forceOpen == true then
		return TradeSkillIsPlayerCraft()
	end
	return false
end

local function ProfessionInfo()
	local professionId
	if C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo then
		local info = SafeCall(C_TradeSkillUI.GetBaseProfessionInfo)
		if type(info) == "table" and HuckIdentity.CanAccessTable(info) then
			local name = HuckIdentity.StoreValue(info.professionName)
			if type(name) ~= "string" or name == "" then
				name = HuckIdentity.StoreValue(info.parentProfessionName)
			end
			professionId = HuckIdentity.StoreValue(info.professionID)
			if type(name) == "string" and name ~= "" then
				return name, professionId
			end
		end
	end
	if type(GetTradeSkillLine) == "function" then
		local name = HuckIdentity.StoreValue(SafeCall(GetTradeSkillLine))
		if type(name) == "string" and name ~= "" then
			return name, professionId
		end
	end
	return nil, professionId
end

local function SpellIdFromLink(link)
	if type(link) ~= "string" then
		return nil
	end
	local id = string.match(link, "Henchant:(%d+)")
	if id == nil then
		id = string.match(link, "Hspell:(%d+)")
	end
	if id == nil then
		id = string.match(link, "Htrade:(%d+)")
	end
	if id == nil then
		return nil
	end
	return tonumber(id)
end

function HuckCapture._profession.RecipeItemIdFromLink(link)
	if type(link) ~= "string" or link == "" then
		return nil
	end
	if C_Item and C_Item.GetItemInfoInstant then
		local itemId = HuckIdentity.StoreValue(SafeCall(C_Item.GetItemInfoInstant, link))
		if type(itemId) == "number" then
			return itemId
		end
	end
	local matched = string.match(link, "item:(%d+)")
	if matched ~= nil then
		return tonumber(matched)
	end
	return nil
end

function HuckCapture._profession.RecipeStableKey(profession, name)
	local prof = HuckIdentity.StoreValue(profession)
	local recipeName = HuckIdentity.StoreValue(name)
	if type(prof) == "string" and prof ~= "" and type(recipeName) == "string" and recipeName ~= "" then
		return prof .. ":" .. recipeName
	end
	if type(recipeName) == "string" and recipeName ~= "" then
		return recipeName
	end
	return nil
end

local function AddRecipeRow(items, seen, recipeId, spellId, name, profession, professionId)
	local storedRecipe = HuckIdentity.StoreValue(recipeId)
	local storedSpell = HuckIdentity.StoreValue(spellId)
	if storedRecipe == nil then
		storedRecipe = storedSpell
	end
	if type(storedRecipe) ~= "number" and type(storedSpell) ~= "number" and type(storedRecipe) ~= "string" then
		storedRecipe = HuckCapture._profession.RecipeStableKey(profession, name)
	end
	if type(storedRecipe) ~= "number" and type(storedSpell) ~= "number" and type(storedRecipe) ~= "string" then
		return
	end
	local key = storedRecipe
	if key == nil then
		key = storedSpell
	end
	if profession ~= nil then
		key = tostring(key) .. ":" .. tostring(profession)
	end
	if seen[key] then
		return
	end
	seen[key] = true
	local row = {}
	Put(row, "recipeId", storedRecipe)
	Put(row, "spellId", storedSpell)
	Put(row, "name", HuckIdentity.StoreValue(name))
	Put(row, "profession", HuckIdentity.StoreValue(profession))
	Put(row, "professionId", HuckIdentity.StoreValue(professionId))
	items[#items + 1] = row
end

local function ScanCTradeSkillRecipes(items, seen, profession, professionId)
	if not (C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeInfo) then
		return
	end
	local recipeIDs = SafeCall(C_TradeSkillUI.GetAllRecipeIDs)
	if type(recipeIDs) ~= "table" or not HuckIdentity.CanAccessTable(recipeIDs) then
		return
	end
	pcall(function()
		local i = 1
		while i <= #recipeIDs and #items < MAX_RECIPES do
			local recipeID = HuckIdentity.StoreValue(recipeIDs[i])
			if type(recipeID) == "number" then
				local info = SafeCall(C_TradeSkillUI.GetRecipeInfo, recipeID)
				if type(info) == "table" and HuckIdentity.CanAccessTable(info) then
					if HuckIdentity.StoreValue(info.learned) ~= false and HuckIdentity.StoreValue(info.isDummyRecipe) ~= true then
						local id = HuckIdentity.StoreValue(info.recipeID)
						if type(id) ~= "number" then
							id = recipeID
						end
						AddRecipeRow(items, seen, id, id, info.name, profession, professionId)
					end
				end
			end
			i = i + 1
		end
	end)
end

local function ScanClassicTradeSkillRecipes(items, seen, profession, professionId)
	if type(GetNumTradeSkills) ~= "function" or type(GetTradeSkillInfo) ~= "function" then
		return false, 0, 0
	end
	local num = HuckIdentity.StoreValue(SafeCall(GetNumTradeSkills))
	if type(num) ~= "number" then
		return false, 0, 0
	end
	local attempted = 0
	local storedBefore = #items
	local index = 1
	while index <= num and #items < MAX_RECIPES do
		local name, skillType = SafeCall(GetTradeSkillInfo, index)
		local storedType = HuckIdentity.StoreValue(skillType)
		if storedType ~= "header" and storedType ~= "subheader" then
			attempted = attempted + 1
			local spellId
			if type(GetTradeSkillRecipeLink) == "function" then
				spellId = SpellIdFromLink(HuckIdentity.StoreValue(SafeCall(GetTradeSkillRecipeLink, index)))
			end
			local itemId
			if spellId == nil and type(GetTradeSkillItemLink) == "function" then
				itemId = HuckCapture._profession.RecipeItemIdFromLink(HuckIdentity.StoreValue(SafeCall(GetTradeSkillItemLink, index)))
			end
			if type(spellId) == "number" then
				AddRecipeRow(items, seen, spellId, spellId, name, profession, professionId)
			elseif type(itemId) == "number" then
				AddRecipeRow(items, seen, itemId, nil, name, profession, professionId)
			else
				AddRecipeRow(items, seen, HuckCapture._profession.RecipeStableKey(profession, name), nil, name, profession, professionId)
			end
		end
		index = index + 1
	end
	return true, attempted, #items - storedBefore
end

function HuckCapture._profession.ScanCraftRecipes(items, seen, profession, professionId)
	if type(GetNumCrafts) ~= "function" or type(GetCraftInfo) ~= "function" then
		return false, 0, 0
	end
	local num = HuckIdentity.StoreValue(SafeCall(GetNumCrafts))
	if type(num) ~= "number" then
		return false, 0, 0
	end
	local attempted = 0
	local storedBefore = #items
	local index = 1
	while index <= num and #items < MAX_RECIPES do
		local name, _, craftType = SafeCall(GetCraftInfo, index)
		local storedType = HuckIdentity.StoreValue(craftType)
		if storedType ~= "header" and storedType ~= "subheader" then
			attempted = attempted + 1
			local spellId
			if type(GetCraftRecipeLink) == "function" then
				spellId = SpellIdFromLink(HuckIdentity.StoreValue(SafeCall(GetCraftRecipeLink, index)))
			end
			local itemId
			if spellId == nil and type(GetCraftItemLink) == "function" then
				itemId = HuckCapture._profession.RecipeItemIdFromLink(HuckIdentity.StoreValue(SafeCall(GetCraftItemLink, index)))
			end
			if type(spellId) == "number" then
				AddRecipeRow(items, seen, spellId, spellId, name, profession, professionId)
			elseif type(itemId) == "number" then
				AddRecipeRow(items, seen, itemId, nil, name, profession, professionId)
			else
				AddRecipeRow(items, seen, HuckCapture._profession.RecipeStableKey(profession, name), nil, name, profession, professionId)
			end
		end
		index = index + 1
	end
	return true, attempted, #items - storedBefore
end

function HuckCapture._profession.ScanCTradeSkillRecipesCounted(items, seen, profession, professionId)
	if not (C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeInfo) then
		return false, 0, 0
	end
	local recipeIDs = SafeCall(C_TradeSkillUI.GetAllRecipeIDs)
	if type(recipeIDs) ~= "table" or not HuckIdentity.CanAccessTable(recipeIDs) then
		return false, 0, 0
	end
	local attempted = 0
	local storedBefore = #items
	ScanCTradeSkillRecipes(items, seen, profession, professionId)
	local i = 1
	while i <= #recipeIDs do
		local recipeID = HuckIdentity.StoreValue(recipeIDs[i])
		if type(recipeID) == "number" then
			attempted = attempted + 1
		end
		i = i + 1
	end
	return true, attempted, #items - storedBefore
end

function HuckCapture._profession.ProfessionInfoForKind(kind)
	if kind == "craft" then
		if HuckCapture._profession.craftOpen == true and type(GetCraftDisplaySkillLine) == "function" then
			local name = HuckIdentity.StoreValue(SafeCall(GetCraftDisplaySkillLine))
			if type(name) == "string" and name ~= "" then
				return name, nil
			end
		end
		return nil, nil
	end
	return ProfessionInfo()
end

local function ScanOpenProfessionRecipes(kind)
	if kind == nil and HuckCapture._profession.craftOpen == true then
		kind = "craft"
	end
	local items = {}
	local seen = {}
	local profession, professionId = HuckCapture._profession.ProfessionInfoForKind(kind)
	local enumerated = false
	local attempted = 0
	local stored = 0
	if kind == "craft" then
		if HuckCapture._profession.craftOpen == true then
			local kEnum, kAttempted, kStored = HuckCapture._profession.ScanCraftRecipes(items, seen, profession, professionId)
			if kEnum then
				enumerated = true
				attempted = attempted + kAttempted
				stored = stored + kStored
			end
		end
		return items, profession, professionId, enumerated, attempted, stored
	end
	local cEnum, cAttempted, cStored = HuckCapture._profession.ScanCTradeSkillRecipesCounted(items, seen, profession, professionId)
	if cEnum then
		enumerated = true
		attempted = attempted + cAttempted
		stored = stored + cStored
	end
	if #items == 0 then
		local tEnum, tAttempted, tStored = ScanClassicTradeSkillRecipes(items, seen, profession, professionId)
		if tEnum then
			enumerated = true
			attempted = attempted + tAttempted
			stored = stored + tStored
		end
	end
	return items, profession, professionId, enumerated, attempted, stored
end

local function RecipeKey(row)
	if type(row) ~= "table" then
		return nil
	end
	if type(row.spellId) ~= "number" and type(row.recipeId) == "number" then
		local key = "item:" .. tostring(row.recipeId)
		if type(row.profession) == "string" and row.profession ~= "" then
			return key .. ":" .. row.profession
		end
		return key
	end
	if type(row.recipeId) == "number" or type(row.recipeId) == "string" then
		return row.recipeId
	end
	if type(row.spellId) == "number" or type(row.spellId) == "string" then
		return row.spellId
	end
	if type(row.profession) == "string" and type(row.name) == "string" then
		return HuckCapture._profession.RecipeStableKey(row.profession, row.name)
	end
	return nil
end

local function SameProfession(row, profession, professionId)
	if type(row) ~= "table" then
		return false
	end
	if type(profession) == "string" and profession ~= "" and row.profession == profession then
		return true
	end
	if type(professionId) == "number" and row.professionId == professionId then
		return true
	end
	return false
end

local function HasProfessionName(row)
	return type(row) == "table" and type(row.profession) == "string" and row.profession ~= ""
end

local function MergeProfessionRecipes(existing, profession, professionId, scanned)
	if type(scanned) ~= "table" or #scanned == 0 then
		return existing
	end
	local named = type(profession) == "string" and profession ~= ""
	local scannedKeys = {}
	local i = 1
	while i <= #scanned do
		local key = RecipeKey(scanned[i])
		if key ~= nil then
			scannedKeys[key] = true
		end
		i = i + 1
	end
	local out = {}
	local keptKeys = {}
	i = 1
	while i <= #existing do
		local row = existing[i]
		if type(row) == "table" then
			local key = RecipeKey(row)
			local drop = false
			if named then
				if SameProfession(row, profession, professionId) then
					drop = true
				elseif key ~= nil and scannedKeys[key] then
					drop = true
				end
			elseif key ~= nil and scannedKeys[key] and not HasProfessionName(row) then
				drop = true
			end
			if not drop then
				out[#out + 1] = row
				if key ~= nil then
					keptKeys[key] = true
				end
			end
		end
		i = i + 1
	end
	i = 1
	while i <= #scanned do
		local row = scanned[i]
		local key = RecipeKey(row)
		if key == nil or not keptKeys[key] then
			out[#out + 1] = row
			if key ~= nil then
				keptKeys[key] = true
			end
		end
		i = i + 1
	end
	return out
end

local function CollectRecipes(character, capturedAt, serverTime, forceOpen)
	local function copyScan(row)
		if type(row) ~= "table" then
			return nil
		end
		local out = {}
		if type(row.profession) == "string" then
			out.profession = row.profession
		end
		if type(row.professionId) == "number" then
			out.professionId = row.professionId
		end
		if type(row.cachedAt) == "string" then
			out.cachedAt = row.cachedAt
		end
		if type(row.cachedServerTime) == "number" then
			out.cachedServerTime = row.cachedServerTime
		end
		if type(row.recipeCount) == "number" then
			out.recipeCount = row.recipeCount
		end
		if out.profession == nil and type(out.professionId) ~= "number" then
			return nil
		end
		return out
	end
	local function copyScans(scans)
		local out = {}
		if type(scans) ~= "table" then
			return out
		end
		scans = PackArray(scans)
		local i = 1
		while i <= #scans do
			local row = copyScan(scans[i])
			if row then
				out[#out + 1] = row
			end
			i = i + 1
		end
		return out
	end
	local function countProfessionRecipes(items, profession, professionId)
		local n = 0
		if type(items) ~= "table" then
			return n
		end
		local i = 1
		while i <= #items do
			if SameProfession(items[i], profession, professionId) then
				n = n + 1
			end
			i = i + 1
		end
		return n
	end
	local function mergeProfessionScan(existing, profession, professionId, scanAt, scanServerTime, recipeCount)
		local out = {}
		local replaced = false
		local i = 1
		while i <= #existing do
			local row = existing[i]
			if SameProfession(row, profession, professionId) then
				if not replaced then
					out[#out + 1] = {
						profession = profession,
						professionId = professionId,
						cachedAt = scanAt,
						cachedServerTime = scanServerTime,
						recipeCount = recipeCount,
					}
					replaced = true
				end
			else
				out[#out + 1] = row
			end
			i = i + 1
		end
		if not replaced and (type(profession) == "string" or type(professionId) == "number") then
			out[#out + 1] = {
				profession = profession,
				professionId = professionId,
				cachedAt = scanAt,
				cachedServerTime = scanServerTime,
				recipeCount = recipeCount,
			}
		end
		return copyScans(out)
	end
	local recipes = {
		scanned = false,
		fromCache = false,
		openAtScan = false,
		items = {},
	}
	local cache = HuckDB and HuckDB.recipeCache
	local cachedItems = {}
	if CacheMatches(cache, character) then
		cachedItems = CopyRecipes(cache.items)
	end
	local cachedScans = {}
	if CacheMatches(cache, character) then
		cachedScans = copyScans(cache.scans)
	end
	local function CacheRealm()
		if type(character) ~= "table" then
			return nil
		end
		if type(character.realm) == "string" and character.realm ~= "" then
			return character.realm
		end
		if type(character.normalizedRealm) == "string" and character.normalizedRealm ~= "" then
			return character.normalizedRealm
		end
		if type(character.unitRealm) == "string" and character.unitRealm ~= "" then
			return character.unitRealm
		end
		return nil
	end
	local function WriteRecipeCache(items, scans, cacheAt, cacheServerTime)
		local realm = CacheRealm()
		if type(character) ~= "table" or type(character.name) ~= "string" or type(realm) ~= "string" then
			return nil
		end
		return {
			name = character.name,
			realm = realm,
			cachedAt = cacheAt,
			cachedServerTime = cacheServerTime,
			items = CopyRecipes(items),
			scans = copyScans(scans),
		}
	end
	local function ProfessionIdentityAgrees(profession, professionId)
		local expectedName = HuckCapture._profession.expectedName
		local expectedId = HuckCapture._profession.expectedId
		if expectedName == nil and expectedId == nil then
			return true
		end
		if type(expectedName) == "string" and expectedName ~= "" then
			if type(profession) ~= "string" or profession == "" then
				return false
			end
			return expectedName == profession
		end
		if type(expectedId) == "number" then
			return type(professionId) == "number" and expectedId == professionId
		end
		return true
	end
	local windowReady = TradeSkillIsOpen(forceOpen)
	if windowReady ~= true and HuckCapture._profession.craftOpen == true and type(GetNumCrafts) == "function" then
		local crafts = HuckIdentity.StoreValue(SafeCall(GetNumCrafts))
		if type(crafts) == "number" and crafts > 0 then
			windowReady = true
		end
	end
	if windowReady then
		local scanned, profession, professionId, enumerated, attempted, stored = ScanOpenProfessionRecipes(HuckCapture._profession.kind)
		scanned = CopyRecipes(scanned)
		if ProfessionIdentityAgrees(profession, professionId) ~= true then
			enumerated = false
		end
		local allDropped = enumerated == true and attempted > 0 and stored == 0
		if enumerated == true and allDropped ~= true and #scanned > 0 then
			local items = MergeProfessionRecipes(cachedItems, profession, professionId, scanned)
			local recipeCount = countProfessionRecipes(items, profession, professionId)
			local scans = mergeProfessionScan(cachedScans, profession, professionId, capturedAt, serverTime, recipeCount)
			recipes.scanned = true
			recipes.openAtScan = true
			recipes.cachedAt = capturedAt
			recipes.cachedServerTime = serverTime
			recipes.items = CopyRecipes(items)
			recipes.scans = scans
			return recipes, WriteRecipeCache(items, scans, capturedAt, serverTime)
		end
		if enumerated == true and allDropped ~= true and (type(profession) == "string" or type(professionId) == "number") then
			if countProfessionRecipes(cachedItems, profession, professionId) == 0 then
				local scans = mergeProfessionScan(cachedScans, profession, professionId, capturedAt, serverTime, 0)
				recipes.openAtScan = true
				local cacheAt = capturedAt
				local cacheServerTime = serverTime
				if CacheMatches(cache, character) then
					recipes.fromCache = true
					recipes.cachedAt = cache.cachedAt
					recipes.cachedServerTime = cache.cachedServerTime
					recipes.items = cachedItems
					if type(cache.cachedAt) == "string" then
						cacheAt = cache.cachedAt
					end
					if type(cache.cachedServerTime) == "number" then
						cacheServerTime = cache.cachedServerTime
					end
				else
					recipes.cachedAt = capturedAt
					recipes.cachedServerTime = serverTime
				end
				recipes.scans = scans
				local newCache = WriteRecipeCache(cachedItems, scans, cacheAt, cacheServerTime)
				if newCache ~= nil then
					return recipes, newCache
				end
				return recipes
			end
		end
	end
	if CacheMatches(cache, character) then
		recipes.fromCache = true
		recipes.cachedAt = cache.cachedAt
		recipes.cachedServerTime = cache.cachedServerTime
		recipes.items = cachedItems
		recipes.scans = cachedScans
	end
	return recipes
end

local function AuctionatorV1()
	local auctionator = ReadGlobal("Auctionator")
	if type(auctionator) ~= "table" then
		return nil
	end
	local api
	local ok = pcall(function()
		if type(auctionator.API) == "table" then
			api = auctionator.API.v1
		end
	end)
	if not ok or type(api) ~= "table" then
		return nil
	end
	if type(api.GetAuctionPriceByItemID) ~= "function" and type(api.GetAuctionPriceByItemLink) ~= "function" then
		return nil
	end
	return api
end

local function ItemIdFromLink(link)
	if type(link) ~= "string" or link == "" then
		return nil
	end
	if C_Item and C_Item.GetItemInfoInstant then
		local itemId = HuckIdentity.StoreValue(SafeCall(C_Item.GetItemInfoInstant, link))
		if type(itemId) == "number" then
			return itemId
		end
	end
	local matched = string.match(link, "item:(%d+)")
	if matched ~= nil then
		return tonumber(matched)
	end
	return nil
end

local function AddWanted(wanted, seen, omitted, itemId, link, force)
	if type(itemId) ~= "number" then
		itemId = ItemIdFromLink(link)
	end
	if type(itemId) ~= "number" or seen[itemId] then
		return
	end
	if #wanted >= MAX_PRICE_ITEMS and force ~= true then
		seen[itemId] = true
		if type(omitted) == "table" then
			omitted.count = (omitted.count or 0) + 1
		end
		return
	end
	seen[itemId] = true
	local row = { itemId = itemId }
	if type(link) == "string" and link ~= "" then
		row.link = link
	end
	wanted[#wanted + 1] = row
end

local function AddItemsFrom(wanted, seen, omitted, items, force)
	if type(items) ~= "table" then
		return
	end
	local i = 1
	while i <= #items do
		local item = items[i]
		if type(item) == "table" then
			AddWanted(wanted, seen, omitted, item.itemId, item.link, force)
		end
		i = i + 1
	end
end

local function AddRecipeLink(wanted, seen, omitted, link)
	AddWanted(wanted, seen, omitted, ItemIdFromLink(link), link)
end

local function CollectSchematicItems(wanted, seen, omitted, schematic)
	if type(schematic) ~= "table" or not HuckIdentity.CanAccessTable(schematic) then
		return
	end
	local outputLink = HuckIdentity.StoreValue(schematic.outputItemLink)
	if outputLink == nil then
		outputLink = HuckIdentity.StoreValue(schematic.hyperlink)
	end
	AddWanted(wanted, seen, omitted, HuckIdentity.StoreValue(schematic.outputItemID), outputLink)
	local slots = schematic.reagentSlotSchematics
	if type(slots) ~= "table" or not HuckIdentity.CanAccessTable(slots) then
		return
	end
	local i = 1
	while i <= #slots do
		local slot = slots[i]
		if type(slot) == "table" and HuckIdentity.CanAccessTable(slot) then
			local reagents = slot.reagents
			if type(reagents) == "table" and HuckIdentity.CanAccessTable(reagents) then
				local r = 1
				while r <= #reagents do
					local reagent = reagents[r]
					if type(reagent) == "table" and HuckIdentity.CanAccessTable(reagent) then
						AddWanted(wanted, seen, omitted, HuckIdentity.StoreValue(reagent.itemID), HuckIdentity.StoreValue(reagent.itemLink))
					end
					r = r + 1
				end
			end
		end
		i = i + 1
	end
end

local function CollectRecipeIdItems(wanted, seen, omitted, recipeId)
	if type(recipeId) ~= "number" or not C_TradeSkillUI then
		return
	end
	if C_TradeSkillUI.GetRecipeSchematic then
		CollectSchematicItems(wanted, seen, omitted, SafeCall(C_TradeSkillUI.GetRecipeSchematic, recipeId, false))
	end
	if C_TradeSkillUI.GetRecipeOutputItemData then
		local output = SafeCall(C_TradeSkillUI.GetRecipeOutputItemData, recipeId)
		if type(output) == "table" and HuckIdentity.CanAccessTable(output) then
			AddWanted(wanted, seen, omitted, HuckIdentity.StoreValue(output.itemID), HuckIdentity.StoreValue(output.hyperlink))
		end
	end
	if C_TradeSkillUI.GetRecipeItemLink then
		AddRecipeLink(wanted, seen, omitted, HuckIdentity.StoreValue(SafeCall(C_TradeSkillUI.GetRecipeItemLink, recipeId)))
	end
	if C_TradeSkillUI.GetRecipeInfo then
		local info = SafeCall(C_TradeSkillUI.GetRecipeInfo, recipeId)
		if type(info) == "table" and HuckIdentity.CanAccessTable(info) then
			local itemId = HuckIdentity.StoreValue(info.itemID)
			if type(itemId) ~= "number" then
				itemId = HuckIdentity.StoreValue(info.craftedItemID)
			end
			AddWanted(wanted, seen, omitted, itemId, nil)
		end
	end
	if C_TradeSkillUI.GetRecipeNumReagents and C_TradeSkillUI.GetRecipeReagentItemLink then
		local reagentCount = HuckIdentity.StoreValue(SafeCall(C_TradeSkillUI.GetRecipeNumReagents, recipeId))
		if type(reagentCount) == "number" then
			local r = 1
			while r <= reagentCount do
				AddRecipeLink(wanted, seen, omitted, HuckIdentity.StoreValue(SafeCall(C_TradeSkillUI.GetRecipeReagentItemLink, recipeId, r)))
				r = r + 1
			end
		end
	end
end

local function CollectKnownRecipeItems(wanted, seen, omitted, recipes)
	if type(recipes) ~= "table" or type(recipes.items) ~= "table" then
		return
	end
	local i = 1
	while i <= #recipes.items do
		local row = recipes.items[i]
		if type(row) == "table" then
			local recipeId = row.recipeId
			if type(recipeId) ~= "number" then
				recipeId = row.spellId
			end
			CollectRecipeIdItems(wanted, seen, omitted, recipeId)
		end
		i = i + 1
	end
end

local function CollectClassicRecipeItems(wanted, seen, omitted)
	if type(GetNumTradeSkills) ~= "function" then
		return
	end
	local num = HuckIdentity.StoreValue(SafeCall(GetNumTradeSkills))
	if type(num) ~= "number" or num <= 0 then
		return
	end
	local index = 1
	while index <= num do
		local skillType
		if type(GetTradeSkillInfo) == "function" then
			skillType = select(2, SafeCall(GetTradeSkillInfo, index))
		end
		if HuckIdentity.StoreValue(skillType) ~= "header" and HuckIdentity.StoreValue(skillType) ~= "subheader" then
			if type(GetTradeSkillItemLink) == "function" then
				AddRecipeLink(wanted, seen, omitted, HuckIdentity.StoreValue(SafeCall(GetTradeSkillItemLink, index)))
			end
			if type(GetTradeSkillNumReagents) == "function" and type(GetTradeSkillReagentItemLink) == "function" then
				local reagentCount = HuckIdentity.StoreValue(SafeCall(GetTradeSkillNumReagents, index))
				if type(reagentCount) == "number" then
					local r = 1
					while r <= reagentCount do
						AddRecipeLink(wanted, seen, omitted, HuckIdentity.StoreValue(SafeCall(GetTradeSkillReagentItemLink, index, r)))
						r = r + 1
					end
				end
			end
		end
		index = index + 1
	end
end

local function LookupPrice(api, fnName, ...)
	local fn = api[fnName]
	if type(fn) ~= "function" then
		return nil
	end
	return HuckIdentity.StoreValue(SafeCall(fn, PRICE_CALLER, ...))
end

local function PriceRow(api, itemId, link)
	local unitPrice
	local age
	if type(link) == "string" then
		unitPrice = LookupPrice(api, "GetAuctionPriceByItemLink", link)
		age = LookupPrice(api, "GetAuctionAgeByItemLink", link)
	end
	if type(unitPrice) ~= "number" then
		unitPrice = LookupPrice(api, "GetAuctionPriceByItemID", itemId)
	end
	if type(age) ~= "number" then
		age = LookupPrice(api, "GetAuctionAgeByItemID", itemId)
	end
	local vendorPrice = LookupPrice(api, "GetVendorPriceByItemID", itemId)
	if type(vendorPrice) ~= "number" and type(link) == "string" then
		vendorPrice = LookupPrice(api, "GetVendorPriceByItemLink", link)
	end
	local row = { itemId = itemId }
	if type(unitPrice) == "number" then
		row.unitPrice = unitPrice
	end
	if type(age) == "number" then
		row.age = age
	end
	if type(vendorPrice) == "number" then
		row.vendorPrice = vendorPrice
	end
	if HuckAdvice ~= nil and type(HuckAdvice.ReadSellValue) == "function" then
		local inject = HuckAdvice.inject
		if type(inject) ~= "table" then
			inject = {}
		end
		local sellValue, sellState = HuckAdvice.ReadSellValue(itemId, inject)
		if type(sellState) == "string" then
			row.sellValueState = sellState
		end
		if type(sellValue) == "number" then
			row.sellValue = sellValue
		end
	end
	return row
end

if HuckCapture ~= nil then
	HuckCapture.AuctionatorPresent = function()
		return AuctionatorV1() ~= nil
	end
	HuckCapture.QuoteItem = function(itemId, link)
		if type(HuckCapture.WatchAuctionatorScan) == "function" then
			HuckCapture.WatchAuctionatorScan()
		end
		local api = AuctionatorV1()
		if api == nil then
			return nil
		end
		if type(itemId) ~= "number" then
			itemId = ItemIdFromLink(link)
		end
		if type(itemId) ~= "number" then
			return nil
		end
		return PriceRow(api, itemId, link)
	end
end

local function CollectPrices(equipment, bags, bank, recipes)
	local api = AuctionatorV1()
	if api == nil then
		return nil, {
			providerPresent = false,
			queried = 0,
			omitted = 0,
			cap = MAX_PRICE_ITEMS,
		}
	end
	local wanted = {}
	local seen = {}
	local omitted = { count = 0 }
	AddItemsFrom(wanted, seen, omitted, equipment, true)
	if type(bags) == "table" then
		AddItemsFrom(wanted, seen, omitted, bags.items, true)
	end
	if type(bank) == "table" then
		AddItemsFrom(wanted, seen, omitted, bank.items, true)
	end
	pcall(CollectKnownRecipeItems, wanted, seen, omitted, recipes)
	pcall(CollectClassicRecipeItems, wanted, seen, omitted)
	pcall(function()
		if HuckDisenchantTable == nil or type(HuckDisenchantTable.MaterialIds) ~= "function" then
			return
		end
		local owned = {}
		local function add(list)
			if type(list) ~= "table" then
				return
			end
			local n = 1
			while n <= #list do
				if type(list[n]) == "table" then
					owned[#owned + 1] = list[n]
				end
				n = n + 1
			end
		end
		add(equipment)
		if type(bags) == "table" then
			add(bags.items)
		end
		if type(bank) == "table" then
			add(bank.items)
		end
		local override
		if HuckAdvice ~= nil then
			override = HuckAdvice.tableOverride
		end
		local client = CollectClient()
		local ruleset
		if type(client) == "table" then
			ruleset = client.ruleset
		end
		local ids = HuckDisenchantTable.MaterialIds(owned, override, client, ruleset)
		local m = 1
		while m <= #ids do
			AddWanted(wanted, seen, omitted, ids[m], nil)
			m = m + 1
		end
	end)
	local items = {}
	local i = 1
	while i <= #wanted do
		local want = wanted[i]
		items[#items + 1] = PriceRow(api, want.itemId, want.link)
		i = i + 1
	end
	return {
		source = "Auctionator",
		items = PackArray(items),
	}, {
		providerPresent = true,
		queried = #wanted,
		omitted = omitted.count,
		cap = MAX_PRICE_ITEMS,
	}
end

local function PriceMap(prices)
	local map = {}
	if type(prices) ~= "table" or type(prices.items) ~= "table" then
		return map
	end
	local i = 1
	while i <= #prices.items do
		local row = prices.items[i]
		if type(row) == "table" and type(row.itemId) == "number" then
			map[row.itemId] = row
		end
		i = i + 1
	end
	return map
end

local function EmptyValueGroup()
	return { value = 0, priced = 0, unpriced = 0, boundValue = 0, boundCount = 0 }
end

local function EquipmentSlotIsBound(slot, item)
	if type(item) == "table" then
		if item.bound == true then
			return true
		end
		if item.bound == false then
			return false
		end
	end
	local bound = ReadEquipmentBound(slot)
	if bound == true then
		return true
	end
	if bound == false then
		return false
	end
	return true
end

local function AddValuedItem(group, priceMap, itemId, count, bound)
	if type(itemId) ~= "number" then
		return
	end
	local qty = count
	if type(qty) ~= "number" or qty <= 0 then
		qty = 1
	end
	local row = priceMap[itemId]
	local sellValue
	local unitPrice
	if type(row) == "table" then
		if type(row.sellValue) == "number" then
			sellValue = row.sellValue
		end
		if type(row.unitPrice) == "number" then
			unitPrice = row.unitPrice
		end
	end
	local unit = 0
	local priced = false
	if bound == true then
		if type(sellValue) == "number" then
			unit = sellValue
			priced = true
		end
		group.boundValue = group.boundValue + (unit * qty)
		group.boundCount = group.boundCount + 1
	else
		if type(unitPrice) == "number" then
			unit = unitPrice
			priced = true
		elseif type(sellValue) == "number" then
			unit = sellValue
			priced = true
		end
	end
	group.value = group.value + (unit * qty)
	if priced then
		group.priced = group.priced + 1
	else
		group.unpriced = group.unpriced + 1
	end
end

local function ValueItemList(items, priceMap, boundByDefault)
	local group = EmptyValueGroup()
	if type(items) ~= "table" then
		return group
	end
	local i = 1
	while i <= #items do
		local item = items[i]
		if type(item) == "table" then
			local bound = boundByDefault
			if item.bound == true then
				bound = true
			elseif item.bound == false then
				bound = false
			end
			AddValuedItem(group, priceMap, item.itemId, item.count, bound)
		end
		i = i + 1
	end
	return group
end

local function ValueEquipment(items, priceMap)
	local group = EmptyValueGroup()
	if type(items) ~= "table" then
		return group
	end
	local i = 1
	while i <= #items do
		local item = items[i]
		if type(item) == "table" then
			AddValuedItem(group, priceMap, item.itemId, 1, EquipmentSlotIsBound(item.slot, item))
		end
		i = i + 1
	end
	return group
end

local function CollectWealth(character, equipment, bags, bank, prices)
	local priceMap = PriceMap(prices)
	local bagItems
	if type(bags) == "table" then
		bagItems = bags.items
	end
	local bankItems
	local bankFromCache = false
	if type(bank) == "table" then
		bankItems = bank.items
		bankFromCache = bank.fromCache == true
	end
	local bagGroup = ValueItemList(bagItems, priceMap, false)
	local bankGroup = ValueItemList(bankItems, priceMap, false)
	bankGroup.fromCache = bankFromCache
	local equipGroup = ValueEquipment(equipment, priceMap)
	local itemsValue = bagGroup.value + bankGroup.value + equipGroup.value
	local boundValue = bagGroup.boundValue + bankGroup.boundValue + equipGroup.boundValue
	local priced = bagGroup.priced + bankGroup.priced + equipGroup.priced
	local unpriced = bagGroup.unpriced + bankGroup.unpriced + equipGroup.unpriced
	local wealth = {
		itemsValue = itemsValue,
		boundValue = boundValue,
		priced = priced,
		unpriced = unpriced,
		bags = bagGroup,
		bank = bankGroup,
		equipment = equipGroup,
	}
	local gold
	if type(character) == "table" then
		gold = character.money
	end
	if type(gold) == "number" then
		wealth.gold = gold
		wealth.total = gold + itemsValue
	else
		wealth.total = itemsValue
		wealth.incomplete = true
	end
	return wealth
end

local function CollectPriceCoverage(equipment, bags, bank, prices, lookup)
	if type(lookup) ~= "table" then
		lookup = {
			providerPresent = false,
			queried = 0,
			omitted = 0,
			cap = MAX_PRICE_ITEMS,
		}
	end
	local priceMap = PriceMap(prices)
	local counts = {
		staleAfterDays = 7,
		cap = lookup.cap or MAX_PRICE_ITEMS,
		providerPresent = lookup.providerPresent == true,
		queried = lookup.queried or 0,
		omitted = lookup.omitted or 0,
		priced = 0,
		unpriced = 0,
		stale = 0,
		unknownAge = 0,
		noQuote = 0,
		queriedNoPrice = 0,
		vendorFallback = 0,
		capOmitted = 0,
		owned = 0,
	}
	local function boundOf(item, defaultBound)
		if type(item) == "table" then
			if item.bound == true then
				return true
			end
			if item.bound == false then
				return false
			end
		end
		return defaultBound
	end
	local function coverRow(itemId, bound)
		if type(itemId) ~= "number" then
			return
		end
		counts.owned = counts.owned + 1
		local row = priceMap[itemId]
		local sellValue
		local unitPrice
		local age
		if type(row) == "table" then
			if type(row.sellValue) == "number" then
				sellValue = row.sellValue
			end
			if type(row.unitPrice) == "number" then
				unitPrice = row.unitPrice
			end
			if type(row.age) == "number" then
				age = row.age
			end
		end
		if lookup.providerPresent ~= true then
			counts.unpriced = counts.unpriced + 1
			return
		end
		if type(row) ~= "table" then
			counts.unpriced = counts.unpriced + 1
			counts.capOmitted = counts.capOmitted + 1
			return
		end
		local priced = false
		if bound == true then
			if type(sellValue) == "number" then
				priced = true
			elseif type(unitPrice) ~= "number" then
				counts.queriedNoPrice = counts.queriedNoPrice + 1
			end
		else
			if type(unitPrice) ~= "number" then
				counts.noQuote = counts.noQuote + 1
				if type(sellValue) ~= "number" then
					counts.queriedNoPrice = counts.queriedNoPrice + 1
				end
			end
			if type(unitPrice) == "number" then
				priced = true
				if type(age) == "number" then
					if age >= 7 then
						counts.stale = counts.stale + 1
					end
				else
					counts.unknownAge = counts.unknownAge + 1
				end
			elseif type(sellValue) == "number" then
				priced = true
				counts.vendorFallback = counts.vendorFallback + 1
			end
		end
		if priced then
			counts.priced = counts.priced + 1
		else
			counts.unpriced = counts.unpriced + 1
		end
	end
	local function coverList(items, defaultBound)
		if type(items) ~= "table" then
			return
		end
		local i = 1
		while i <= #items do
			local item = items[i]
			if type(item) == "table" then
				coverRow(item.itemId, boundOf(item, defaultBound))
			end
			i = i + 1
		end
	end
	local bagItems
	if type(bags) == "table" then
		bagItems = bags.items
	end
	local bankItems
	if type(bank) == "table" then
		bankItems = bank.items
	end
	coverList(bagItems, false)
	coverList(bankItems, false)
	if type(equipment) == "table" then
		local i = 1
		while i <= #equipment do
			local item = equipment[i]
			if type(item) == "table" then
				coverRow(item.itemId, EquipmentSlotIsBound(item.slot, item))
			end
			i = i + 1
		end
	end
	return counts
end

if HuckCapture ~= nil then
	HuckCapture.CollectPriceCoverage = CollectPriceCoverage
end

local function CollectSkills()
	local skills = {}
	if not (C_SkillInfo and C_SkillInfo.GetNumSkillLines and C_SkillInfo.GetSkillLineInfo) then
		return skills, false
	end
	local numLines = HuckIdentity.StoreValue(SafeCall(C_SkillInfo.GetNumSkillLines))
	if type(numLines) ~= "number" or numLines < 0 then
		return skills, false
	end
	local index = 1
	while index <= numLines do
		local info = SafeCall(C_SkillInfo.GetSkillLineInfo, index)
		if type(info) == "table" and HuckIdentity.CanAccessTable(info) and not IsTrue(info.isHeader) then
			local row = { index = index }
			Put(row, "skillId", HuckIdentity.StoreValue(info.skillID))
			Put(row, "name", HuckIdentity.StoreValue(info.name))
			Put(row, "rank", HuckIdentity.StoreValue(info.rank))
			Put(row, "maxRank", HuckIdentity.StoreValue(info.maxRank))
			Put(row, "modifier", HuckIdentity.StoreValue(info.modifier))
			Put(row, "tempPoints", HuckIdentity.StoreValue(info.tempPoints))
			Put(row, "category", HuckIdentity.StoreValue(info.skillLineCategoryID))
			Put(row, "parentSkillLineID", HuckIdentity.StoreValue(info.parentSkillLineID))
			skills[#skills + 1] = row
		end
		index = index + 1
	end
	return PackArray(skills), true
end

local function AddObjectives(quest, questID)
	if not (questID and C_QuestLog and C_QuestLog.GetQuestObjectives) then
		return
	end
	local objectives = SafeCall(C_QuestLog.GetQuestObjectives, questID)
	if type(objectives) ~= "table" or not HuckIdentity.CanAccessTable(objectives) then
		return
	end
	pcall(function()
		local n = 1
		while n <= #objectives do
			local obj = objectives[n]
			if type(obj) == "table" and HuckIdentity.CanAccessTable(obj) then
				quest.objectives[#quest.objectives + 1] = {
					text = HuckIdentity.StoreValue(obj.text),
					type = HuckIdentity.StoreValue(obj.type),
					have = HuckIdentity.StoreValue(obj.numFulfilled),
					need = HuckIdentity.StoreValue(obj.numRequired),
					finished = HuckIdentity.StoreValue(obj.finished),
				}
			end
			n = n + 1
		end
	end)
end

local function CollectQuests()
	local quests = {}
	if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then
		return quests, false
	end
	local numShown = HuckIdentity.StoreValue(SafeCall(C_QuestLog.GetNumQuestLogEntries))
	if type(numShown) ~= "number" or numShown < 0 then
		return quests, false
	end
	local index = 1
	while index <= numShown do
		local info = SafeCall(C_QuestLog.GetInfo, index)
		if type(info) == "table" and HuckIdentity.CanAccessTable(info) and not IsTrue(info.isHeader) then
			local questID = info.questID
			local quest = { objectives = {} }
			local logIndex = info.questLogIndex
			if logIndex == nil then
				logIndex = index
			end
			Put(quest, "questLogIndex", HuckIdentity.StoreValue(logIndex))
			Put(quest, "questId", HuckIdentity.StoreValue(questID))
			Put(quest, "title", HuckIdentity.StoreValue(info.title))
			Put(quest, "level", HuckIdentity.StoreValue(info.level))
			Put(quest, "difficultyLevel", HuckIdentity.StoreValue(info.difficultyLevel))
			if questID and C_QuestLog.IsComplete then
				Put(quest, "isComplete", HuckIdentity.StoreValue(SafeCall(C_QuestLog.IsComplete, questID)))
			end
			if questID and C_QuestLog.IsFailed then
				Put(quest, "isFailed", HuckIdentity.StoreValue(SafeCall(C_QuestLog.IsFailed, questID)))
			end
			AddObjectives(quest, questID)
			quests[#quests + 1] = quest
		end
		index = index + 1
	end
	return PackArray(quests), true
end

local function CopyCompletedQuestIds(source)
	local out = {}
	if type(source) ~= "table" or not HuckIdentity.CanAccessTable(source) then
		return out
	end
	local i = 1
	while i <= #source do
		local stored = HuckIdentity.StoreValue(source[i])
		if type(stored) == "number" then
			out[#out + 1] = stored
		end
		i = i + 1
	end
	if #out > 0 then
		return out
	end
	pcall(function()
		for key, value in pairs(source) do
			if type(key) == "number" and (value == true or value == 1) then
				out[#out + 1] = key
			end
		end
	end)
	if #out > 1 then
		table.sort(out)
	end
	return out
end

local function CollectCompletedQuests()
	local ids
	if C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs then
		ids = CopyCompletedQuestIds(SafeCall(C_QuestLog.GetAllCompletedQuestIDs))
	elseif C_QuestLog and C_QuestLog.GetCompletedQuestIDs then
		ids = CopyCompletedQuestIds(SafeCall(C_QuestLog.GetCompletedQuestIDs))
	elseif type(GetQuestsCompleted) == "function" then
		ids = CopyCompletedQuestIds(SafeCall(GetQuestsCompleted))
	else
		return nil
	end
	local capped, total, truncated = CapNumberList(ids, MAX_COMPLETED_QUESTS)
	local section = {
		ids = capped,
		count = total,
	}
	if truncated then
		section.truncated = true
	end
	return section
end

local function SpellName(spellID)
	local storedID = HuckIdentity.StoreValue(spellID)
	if storedID == nil then
		return nil
	end
	if C_Spell and C_Spell.GetSpellName then
		local name = HuckIdentity.StoreValue(SafeCall(C_Spell.GetSpellName, storedID))
		if type(name) == "string" and name ~= "" then
			return name
		end
	end
	if C_Spell and C_Spell.GetSpellInfo then
		local info = SafeCall(C_Spell.GetSpellInfo, storedID)
		if type(info) == "table" and HuckIdentity.CanAccessTable(info) then
			local name = HuckIdentity.StoreValue(info.name)
			if type(name) == "string" and name ~= "" then
				return name
			end
		end
	end
	if type(GetSpellInfo) == "function" then
		local name = HuckIdentity.StoreValue(SafeCall(GetSpellInfo, storedID))
		if type(name) == "string" and name ~= "" then
			return name
		end
	end
	return nil
end

local function EntryIDFrom(nodeInfo)
	local entryID
	if type(nodeInfo.activeEntry) == "table" and HuckIdentity.CanAccessTable(nodeInfo.activeEntry) then
		entryID = HuckIdentity.StoreValue(nodeInfo.activeEntry.entryID)
	end
	if entryID == nil and type(nodeInfo.entryIDs) == "table" and HuckIdentity.CanAccessTable(nodeInfo.entryIDs) then
		entryID = HuckIdentity.StoreValue(nodeInfo.entryIDs[1])
	end
	return entryID
end

local function PurchasedRanks(nodeInfo)
	local ranks = HuckIdentity.StoreValue(nodeInfo.ranksPurchased)
	if type(ranks) ~= "number" then
		ranks = HuckIdentity.StoreValue(nodeInfo.currentRank)
	end
	return ranks
end

local function NodeFrom(configID, nodeID, nodeInfo)
	local node = { nodeId = HuckIdentity.StoreValue(nodeID) }
	Put(node, "rank", HuckIdentity.StoreValue(nodeInfo.ranksPurchased))
	Put(node, "activeRank", HuckIdentity.StoreValue(nodeInfo.activeRank))
	Put(node, "currentRank", HuckIdentity.StoreValue(nodeInfo.currentRank))
	Put(node, "maxRank", HuckIdentity.StoreValue(nodeInfo.maxRanks))
	local entryID = EntryIDFrom(nodeInfo)
	if entryID ~= nil and C_Traits and C_Traits.GetEntryInfo then
		local entryInfo = SafeCall(C_Traits.GetEntryInfo, configID, entryID)
		if type(entryInfo) == "table" and HuckIdentity.CanAccessTable(entryInfo) then
			node.entryId = entryID
			local definitionID = HuckIdentity.StoreValue(entryInfo.definitionID)
			if definitionID ~= nil then
				node.definitionId = definitionID
				if C_Traits.GetDefinitionInfo then
					local defInfo = SafeCall(C_Traits.GetDefinitionInfo, definitionID)
					if type(defInfo) == "table" and HuckIdentity.CanAccessTable(defInfo) then
						Put(node, "spellId", HuckIdentity.StoreValue(defInfo.spellID))
						local overrideName = HuckIdentity.StoreValue(defInfo.overrideName)
						if type(overrideName) == "string" and overrideName ~= "" then
							Put(node, "name", overrideName)
						end
					end
				end
			end
		end
	end
	if node.name == nil then
		Put(node, "name", SpellName(node.spellId))
	end
	return node
end

local function WalkNodes(configID, tree, nodeIDs)
	local nodes = {}
	if type(nodeIDs) ~= "table" or not HuckIdentity.CanAccessTable(nodeIDs) or not (C_Traits and C_Traits.GetNodeInfo) then
		return nodes
	end
	pcall(function()
		local i = 1
		while i <= #nodeIDs do
			tree.nodeCount = tree.nodeCount + 1
			if tree.nodeCount <= MAX_NODES then
				local nodeID = nodeIDs[i]
				local nodeInfo = SafeCall(C_Traits.GetNodeInfo, configID, nodeID)
				if type(nodeInfo) == "table" and HuckIdentity.CanAccessTable(nodeInfo) then
					local ranks = PurchasedRanks(nodeInfo)
					if type(ranks) == "number" and ranks > 0 then
						tree.purchasedCount = tree.purchasedCount + 1
						nodes[#nodes + 1] = NodeFrom(configID, nodeID, nodeInfo)
					end
				end
			end
			i = i + 1
		end
	end)
	return nodes
end

local function GroupIDsFrom(display)
	local groupIDs = {}
	local i = 1
	while i <= #display do
		if display[i].groupID ~= nil then
			groupIDs[#groupIDs + 1] = display[i].groupID
		end
		i = i + 1
	end
	return groupIDs
end

local function CollectTree(configID, treeID)
	local storedTree = HuckIdentity.StoreValue(treeID)
	if storedTree == nil or not C_Traits then
		return nil
	end
	local tree = { treeId = storedTree, nodeCount = 0, purchasedCount = 0 }
	if C_Traits.GetTreeInfo then
		tree.info = CopyLeaves(SafeCall(C_Traits.GetTreeInfo, configID, treeID), TREE_INFO_FIELDS)
	end
	if C_Traits.GetTreeCurrencyInfo then
		local currency = CopyCurrencyRows(SafeCall(C_Traits.GetTreeCurrencyInfo, configID, treeID, true))
		if #currency > 0 then
			tree.currency = currency
		end
	end
	local display = {}
	if C_Traits.GetGroupDisplayInfoByTreeID then
		display = CopyDisplay(SafeCall(C_Traits.GetGroupDisplayInfoByTreeID, treeID))
		if #display > 0 then
			tree.groupDisplay = display
		end
	end
	local groupCurrency = {}
	if C_Traits.GetGroupCurrencyInfo and #display > 0 then
		local groupIDs = GroupIDsFrom(display)
		if #groupIDs > 0 then
			groupCurrency = CopyGroupCurrency(SafeCall(C_Traits.GetGroupCurrencyInfo, configID, groupIDs))
			if #groupCurrency > 0 then
				tree.groupCurrency = groupCurrency
			end
		end
	end
	local nodeIDs
	if C_Traits.GetTreeNodes then
		nodeIDs = SafeCall(C_Traits.GetTreeNodes, treeID)
	end
	local nodes = WalkNodes(configID, tree, nodeIDs)
	return tree, nodes, GroupsFrom(display, groupCurrency)
end

local function SpecNameFromSpecialization()
	local index
	if C_SpecializationInfo and C_SpecializationInfo.GetSpecialization then
		index = HuckIdentity.StoreValue(SafeCall(C_SpecializationInfo.GetSpecialization))
	elseif type(GetSpecialization) == "function" then
		index = HuckIdentity.StoreValue(SafeCall(GetSpecialization))
	end
	if index == nil then
		return nil
	end
	local name
	if C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo then
		local _, specName = SafeCall(C_SpecializationInfo.GetSpecializationInfo, index)
		name = HuckIdentity.StoreValue(specName)
	elseif type(GetSpecializationInfo) == "function" then
		local _, specName = SafeCall(GetSpecializationInfo, index)
		name = HuckIdentity.StoreValue(specName)
	end
	if type(name) == "string" and name ~= "" then
		return name
	end
	return nil
end

local function SpecNameFromGroups(groups)
	if type(groups) ~= "table" then
		return nil
	end
	local bestName
	local bestSpent = -1
	local i = 1
	while i <= #groups do
		local group = groups[i]
		if type(group) == "table" and type(group.displayName) == "string" then
			local spent = 0
			if type(group.currencyInfos) == "table" then
				local n = 1
				while n <= #group.currencyInfos do
					local row = group.currencyInfos[n]
					if type(row) == "table" and type(row.spent) == "number" then
						spent = spent + row.spent
					end
					n = n + 1
				end
			end
			if spent > bestSpent then
				bestSpent = spent
				bestName = group.displayName
			end
		end
		i = i + 1
	end
	if bestSpent > 0 then
		return bestName
	end
	return nil
end

local function BreakdownFromNodes(nodes)
	local breakdown = {}
	if type(nodes) ~= "table" then
		return breakdown
	end
	local i = 1
	while i <= #nodes do
		local node = nodes[i]
		if type(node) == "table" then
			local row = {}
			Put(row, "name", HuckIdentity.StoreValue(node.name))
			local rank = HuckIdentity.StoreValue(node.rank)
			if type(rank) ~= "number" then
				rank = HuckIdentity.StoreValue(node.currentRank)
			end
			Put(row, "rank", rank)
			Put(row, "maxRank", HuckIdentity.StoreValue(node.maxRank))
			Put(row, "spellId", HuckIdentity.StoreValue(node.spellId))
			if row.name ~= nil or row.spellId ~= nil or row.rank ~= nil then
				breakdown[#breakdown + 1] = row
			end
		end
		i = i + 1
	end
	return breakdown
end

local function CollectLoadout(configID)
	local storedID = HuckIdentity.StoreValue(configID)
	if storedID == nil then
		return nil
	end
	local section = { configId = storedID, trees = {}, nodes = {}, groups = {} }
	if C_Traits and C_Traits.GetConfigInfo then
		section.configInfo = CopyConfigInfo(SafeCall(C_Traits.GetConfigInfo, storedID))
	end
	if C_Traits and C_Traits.GenerateImportString then
		Put(section, "importString", HuckIdentity.StoreValue(SafeCall(C_Traits.GenerateImportString, storedID)))
	end
	if section.configInfo ~= nil then
		Put(section, "loadoutName", HuckIdentity.StoreValue(section.configInfo.name))
	end
	local treeIDs = section.configInfo and section.configInfo.treeIDs
	if type(treeIDs) == "table" then
		local i = 1
		while i <= #treeIDs do
			local tree, treeNodes, treeGroups = CollectTree(storedID, treeIDs[i])
			if tree then
				section.trees[#section.trees + 1] = tree
				AppendList(section.nodes, treeNodes)
				AppendList(section.groups, treeGroups)
			end
			i = i + 1
		end
	end
	local spec = SpecNameFromSpecialization()
	if spec == nil then
		spec = SpecNameFromGroups(section.groups)
	end
	Put(section, "spec", spec)
	local breakdown = BreakdownFromNodes(section.nodes)
	if #breakdown > 0 then
		section.breakdown = breakdown
	end
	return section
end

local function CollectTalents()
	local talents = {}
	local groupIndex
	if C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup then
		groupIndex = HuckIdentity.StoreValue(SafeCall(C_SpecializationInfo.GetActiveSpecGroup))
		Put(talents, "activeSpecGroup", groupIndex)
	end
	local combatConfigID
	if groupIndex ~= nil and C_SpecializationInfo and C_SpecializationInfo.GetCombatConfigIDForSpecGroup then
		combatConfigID = HuckIdentity.StoreValue(SafeCall(C_SpecializationInfo.GetCombatConfigIDForSpecGroup, groupIndex))
		Put(talents, "combatConfigId", combatConfigID)
	end
	local activeConfigID
	if C_ClassTalents and C_ClassTalents.GetActiveConfigID then
		activeConfigID = HuckIdentity.StoreValue(SafeCall(C_ClassTalents.GetActiveConfigID))
		Put(talents, "activeConfigId", activeConfigID)
	end
	if combatConfigID ~= nil then
		talents.combat = CollectLoadout(combatConfigID)
		if type(talents.combat) == "table" then
			Put(talents, "spec", talents.combat.spec)
			Put(talents, "loadoutName", talents.combat.loadoutName)
		end
	end
	if activeConfigID ~= nil and activeConfigID ~= combatConfigID then
		talents.classTalents = CollectLoadout(activeConfigID)
	end
	return talents
end

local function StandingLabel(reaction)
	local stored = HuckIdentity.StoreValue(reaction)
	if type(stored) ~= "number" then
		return nil
	end
	local key = "FACTION_STANDING_LABEL" .. stored
	if type(GetText) == "function" then
		local label = HuckIdentity.StoreValue(SafeCall(GetText, key))
		if type(label) == "string" and label ~= "" and label ~= key then
			return label
		end
	end
	local label = HuckIdentity.StoreValue(ReadGlobal(key))
	if type(label) == "string" and label ~= "" then
		return label
	end
	return nil
end

local function ReputationNumFactions()
	return HuckIdentity.StoreValue(SafeCall(C_Reputation.GetNumFactions))
end

local function CaptureCollapsedHeaders()
	local collapsed = {}
	local num = ReputationNumFactions()
	if type(num) ~= "number" then
		return collapsed
	end
	local index = 1
	while index <= num do
		local info = SafeCall(C_Reputation.GetFactionDataByIndex, index)
		if type(info) == "table" and HuckIdentity.CanAccessTable(info) then
			if IsTrue(info.isHeader) and IsTrue(info.isCollapsed) then
				local id = HuckIdentity.StoreValue(info.factionID)
				if id ~= nil then
					collapsed[#collapsed + 1] = id
				end
			end
		end
		index = index + 1
	end
	return collapsed
end

local function ExpandAllReputationHeaders()
	if C_Reputation.ExpandAllFactionHeaders then
		SafeCall(C_Reputation.ExpandAllFactionHeaders)
		return
	end
	if type(ExpandAllFactionHeaders) == "function" then
		SafeCall(ExpandAllFactionHeaders)
		return
	end
	local expand = C_Reputation.ExpandFactionHeader
	if type(expand) ~= "function" then
		expand = ExpandFactionHeader
	end
	if type(expand) ~= "function" then
		return
	end
	local guard = 0
	local again = true
	while again and guard < 50 do
		again = false
		guard = guard + 1
		local num = ReputationNumFactions()
		if type(num) ~= "number" then
			return
		end
		local index = 1
		while index <= num do
			local info = SafeCall(C_Reputation.GetFactionDataByIndex, index)
			if type(info) == "table" and HuckIdentity.CanAccessTable(info) and IsTrue(info.isHeader) and IsTrue(info.isCollapsed) then
				SafeCall(expand, index)
				again = true
				break
			end
			index = index + 1
		end
	end
end

local function RestoreCollapsedHeaders(collapsedIds)
	if type(collapsedIds) ~= "table" or #collapsedIds == 0 then
		return
	end
	local want = {}
	local i = 1
	while i <= #collapsedIds do
		want[collapsedIds[i]] = true
		i = i + 1
	end
	local collapse = C_Reputation.CollapseFactionHeader
	if type(collapse) ~= "function" then
		collapse = CollapseFactionHeader
	end
	if type(collapse) ~= "function" then
		return
	end
	local collapseAt = {}
	local num = ReputationNumFactions()
	if type(num) ~= "number" then
		return
	end
	local index = 1
	while index <= num do
		local info = SafeCall(C_Reputation.GetFactionDataByIndex, index)
		if type(info) == "table" and HuckIdentity.CanAccessTable(info) then
			local id = HuckIdentity.StoreValue(info.factionID)
			if id ~= nil and want[id] then
				collapseAt[#collapseAt + 1] = index
			end
		end
		index = index + 1
	end
	i = #collapseAt
	while i >= 1 do
		SafeCall(collapse, collapseAt[i])
		i = i - 1
	end
end

local function AppendReputationRow(reputations, info)
	local row = {}
	Put(row, "factionId", HuckIdentity.StoreValue(info.factionID))
	Put(row, "name", HuckIdentity.StoreValue(info.name))
	Put(row, "reaction", HuckIdentity.StoreValue(info.reaction))
	Put(row, "standing", HuckIdentity.StoreValue(info.currentStanding))
	Put(row, "standingLabel", StandingLabel(info.reaction))
	Put(row, "min", HuckIdentity.StoreValue(info.currentReactionThreshold))
	Put(row, "max", HuckIdentity.StoreValue(info.nextReactionThreshold))
	Put(row, "isHeader", HuckIdentity.StoreValue(info.isHeader))
	Put(row, "isHeaderWithRep", HuckIdentity.StoreValue(info.isHeaderWithRep))
	reputations[#reputations + 1] = row
end

local function CollectReputationRows()
	local reputations = {}
	local numFactions = ReputationNumFactions()
	if type(numFactions) ~= "number" or numFactions <= 0 then
		return reputations
	end
	local index = 1
	while index <= numFactions and #reputations < MAX_FACTIONS do
		local info = SafeCall(C_Reputation.GetFactionDataByIndex, index)
		if type(info) == "table" and HuckIdentity.CanAccessTable(info) then
			AppendReputationRow(reputations, info)
		end
		index = index + 1
	end
	return reputations
end

local function CollectReputations()
	local reputations = {}
	if not (C_Reputation and C_Reputation.GetNumFactions and C_Reputation.GetFactionDataByIndex) then
		return reputations
	end
	local collapsedIds = {}
	pcall(function()
		collapsedIds = CaptureCollapsedHeaders()
	end)
	pcall(function()
		ExpandAllReputationHeaders()
		reputations = CollectReputationRows()
	end)
	pcall(function()
		RestoreCollapsedHeaders(collapsedIds)
	end)
	return PackArray(reputations)
end

local function CopyTable(src)
	if type(src) ~= "table" then
		return src
	end
	local out = {}
	for key, value in pairs(src) do
		if type(value) == "table" then
			out[key] = CopyTable(value)
		else
			out[key] = value
		end
	end
	return out
end

local SESSION_SECTION_NAMES = {
	"character",
	"location",
	"equipment",
	"bags",
	"skills",
	"quests",
	"talents",
	"recipes",
	"completedQuests",
	"prices",
}
local TABLE_SESSION_SECTIONS = {
	character = true,
	location = true,
	bags = true,
	talents = true,
	recipes = true,
	completedQuests = true,
	prices = true,
}

local sessionCache = {
	name = nil,
	realm = nil,
	sections = {},
}

local LIVE_CHECKERS = {
	character = function(data)
		if type(data) ~= "table" then
			return false
		end
		local named = type(data.name) == "string" and data.name ~= ""
		local realm = type(data.realm) == "string" and data.realm ~= ""
		if not realm and type(data.normalizedRealm) == "string" and data.normalizedRealm ~= "" then
			realm = true
		end
		if not realm and type(data.unitRealm) == "string" and data.unitRealm ~= "" then
			realm = true
		end
		if not named or not realm then
			return false
		end
		if type(data.money) == "number" then
			return true
		end
		if type(data.level) == "number" then
			return true
		end
		if type(data.xp) == "number" then
			return true
		end
		if type(data.xpMax) == "number" then
			return true
		end
		return false
	end,
	equipment = function(data)
		if type(data) ~= "table" then
			return false
		end
		local i = 1
		while i <= #data do
			local item = data[i]
			if type(item) == "table" then
				if item.itemId ~= nil then
					return true
				end
				if type(item.link) == "string" and item.link ~= "" then
					return true
				end
			end
			i = i + 1
		end
		return false
	end,
	bags = function(data)
		if type(data) ~= "table" then
			return false
		end
		if data.enumerated == true then
			return true
		end
		return type(data.items) == "table" and #data.items > 0
	end,
	location = function(data)
		-- A map position is live when the client names a map. Instances never have
		-- one, so being inside an instance also counts as a complete read.
		return type(data) == "table" and (type(data.uiMapId) == "number" or data.inInstance == true)
	end,
	skills = function(data)
		return type(data) == "table" and #data > 0
	end,
	quests = function(data)
		if type(data) ~= "table" then
			return false
		end
		local i = 1
		while i <= #data do
			local quest = data[i]
			if type(quest) == "table" then
				if type(quest.level) == "number" and quest.level > 0 then
					return true
				end
				if quest.isComplete == true then
					return true
				end
				if type(quest.objectives) == "table" and #quest.objectives > 0 then
					return true
				end
			end
			i = i + 1
		end
		return false
	end,
	talents = function(data)
		if type(data) ~= "table" then
			return false
		end
		local combat = data.combat
		if type(combat) ~= "table" then
			return false
		end
		if type(combat.importString) == "string" and combat.importString ~= "" then
			return true
		end
		if type(combat.nodes) == "table" and #combat.nodes > 0 then
			return true
		end
		if type(combat.breakdown) == "table" and #combat.breakdown > 0 then
			return true
		end
		return false
	end,
	recipes = function(data)
		return type(data) == "table" and type(data.items) == "table" and #data.items > 0
	end,
	completedQuests = function(data)
		return type(data) == "table" and type(data.ids) == "table" and #data.ids > 0
	end,
	prices = function(data)
		return type(data) == "table" and data.source == "Auctionator"
	end,
}

local function SectionIsLive(name, data)
	local checker = LIVE_CHECKERS[name]
	if checker == nil then
		return false
	end
	return checker(data)
end

local function ClearSessionCache()
	sessionCache.name = nil
	sessionCache.realm = nil
	sessionCache.sections = {}
end

local function RememberSection(name, data, capturedAt, serverTime, character, lookup)
	if not SectionIsLive(name, data) then
		return
	end
	if type(character) ~= "table" or type(character.name) ~= "string" then
		return
	end
	if type(character.realm) ~= "string" or character.realm == "" then
		if type(character.normalizedRealm) ~= "string" or character.normalizedRealm == "" then
			if type(character.unitRealm) ~= "string" or character.unitRealm == "" then
				return
			end
		end
	end
	if not HuckIdentity.Same(sessionCache, character) then
		ClearSessionCache()
		sessionCache.name = character.name
		sessionCache.realm = character.realm
	end
	local entry = {
		cachedAt = capturedAt,
		cachedServerTime = serverTime,
		data = CopyTable(data),
	}
	if name == "prices" and type(lookup) == "table" then
		entry.lookup = CopyTable(lookup)
	end
	sessionCache.sections[name] = entry
end

local function RememberLiveSections(character, capturedAt, serverTime, sections)
	local i = 1
	while i <= #SESSION_SECTION_NAMES do
		local name = SESSION_SECTION_NAMES[i]
		local extra
		if name == "prices" and type(sections) == "table" then
			extra = sections.priceLookup
		end
		RememberSection(name, sections[name], capturedAt, serverTime, character, extra)
		i = i + 1
	end
end

local function MarkLiveTableSection(data)
	if type(data) ~= "table" then
		return
	end
	if data.fromCache ~= true then
		data.fromCache = false
	end
end

local function CachedSection(name, character)
	if not CacheMatches(sessionCache, character) then
		return nil
	end
	local entry = sessionCache.sections[name]
	if type(entry) ~= "table" or type(entry.data) ~= "table" then
		return nil
	end
	local copy = CopyTable(entry.data)
	if TABLE_SESSION_SECTIONS[name] then
		copy.fromCache = true
		copy.cachedAt = entry.cachedAt
		copy.cachedServerTime = entry.cachedServerTime
		return copy, nil
	end
	return copy, {
		section = name,
		fromCache = true,
		cachedAt = entry.cachedAt,
		cachedServerTime = entry.cachedServerTime,
	}
end

local function ApplyLogoutCache(character, sections)
	local cachedSections
	local i = 1
	while i <= #SESSION_SECTION_NAMES do
		local name = SESSION_SECTION_NAMES[i]
		if not SectionIsLive(name, sections[name]) then
			local copied, meta = CachedSection(name, character)
			if name == "location" and copied ~= nil then
				local live = sections.location
				if type(live) == "table" and type(live.zone) == "string" and live.zone ~= copied.zone then
					copied = nil
				end
			end
			if copied ~= nil then
				sections[name] = copied
				if meta ~= nil then
					if cachedSections == nil then
						cachedSections = {}
					end
					cachedSections[#cachedSections + 1] = meta
				end
			end
		end
		i = i + 1
	end
	return cachedSections
end

local function CollectSessionSections()
	local character = CollectCharacter()
	if HuckItemMetadata ~= nil then
		HuckItemMetadata.BeginScan(character)
	end
	return {
		character = character,
		location = CollectLocation(),
		equipment = CollectEquipment(),
		bags = CollectBags(),
		skills = CollectSkills(),
		quests = CollectQuests(),
		talents = CollectTalents(),
		completedQuests = CollectCompletedQuests(),
	}
end

local function BankForPrices(character)
	local cache = HuckDB and HuckDB.bankCache
	if CacheMatches(cache, character) then
		return cache
	end
	return { items = {} }
end

local function RefreshSessionCache()
	pcall(function()
		local _, capturedAt, serverTime = CollectClient()
		local sections = CollectSessionSections()
		local recipes = CollectRecipes(sections.character, capturedAt, serverTime)
		sections.recipes = recipes
		local prices, lookup = CollectPrices(
			sections.equipment,
			sections.bags,
			BankForPrices(sections.character),
			recipes
		)
		sections.prices = prices
		sections.priceLookup = lookup
		RememberLiveSections(sections.character, capturedAt, serverTime, sections)
	end)
end

local function BuildSnapshot(trigger, opts)
	local client, capturedAt, serverTime = CollectClient()
	local sections = CollectSessionSections()
	local character = sections.character
	local recipes, newRecipeCache = CollectRecipes(character, capturedAt, serverTime, opts.tradeSkillOpen)
	sections.recipes = recipes
	local cachedSections
	if trigger == "logout" then
		cachedSections = ApplyLogoutCache(character, sections)
		character = sections.character
		if HuckTelemetry ~= nil then
			HuckTelemetry.ApplyLogoutReads(sections.character, client)
			character = sections.character
		end
		if not CacheMatches(sessionCache, character) then
			return nil, nil, true
		end
	else
		RememberLiveSections(character, capturedAt, serverTime, sections)
	end
	MarkLiveTableSection(sections.character)
	MarkLiveTableSection(sections.location)
	MarkLiveTableSection(sections.bags)
	MarkLiveTableSection(sections.talents)
	MarkLiveTableSection(sections.recipes)
	MarkLiveTableSection(sections.completedQuests)
	local snapshot = {
		schemaVersion = SCHEMA_VERSION,
		addon = ADDON_NAME,
		addonVersion = ADDON_VERSION,
		capturedAt = capturedAt,
		serverTime = serverTime,
		trigger = trigger,
		client = client,
		character = sections.character,
		location = sections.location,
		equipment = sections.equipment,
		bags = sections.bags,
		skills = sections.skills,
		quests = sections.quests,
		talents = sections.talents,
		reputations = CollectReputations(),
		recipes = sections.recipes,
	}
	if HuckCharacter ~= nil then
		snapshot.professions = HuckCharacter.Summarize(sections.skills, sections.recipes)
		snapshot.characterProgress = HuckCharacter.SummarizeProgress(
			snapshot.reputations,
			sections.quests,
			sections.completedQuests
		)
	end
	if sections.completedQuests ~= nil then
		snapshot.completedQuests = sections.completedQuests
	end
	if cachedSections ~= nil then
		snapshot.cachedSections = cachedSections
	end
	local bank, newCache = CollectBank(opts.bankIsOpen, character, capturedAt, serverTime)
	snapshot.bank = bank
	local prices, lookup = CollectPrices(sections.equipment, sections.bags, bank, sections.recipes)
	if SectionIsLive("prices", prices) then
		sections.prices = prices
		if trigger ~= "logout" then
			RememberSection("prices", prices, capturedAt, serverTime, character, lookup)
		end
		MarkLiveTableSection(sections.prices)
	elseif trigger ~= "logout" then
		sections.prices = nil
	end
	if type(sections.prices) == "table" then
		snapshot.prices = sections.prices
		if lookup == nil or lookup.providerPresent ~= true then
			local cached
			if CacheMatches(sessionCache, character) then
				local entry = sessionCache.sections.prices
				if type(entry) == "table" then
					cached = entry.lookup
				end
			end
			if type(cached) == "table" then
				lookup = cached
			else
				local queried = 0
				if type(sections.prices.items) == "table" then
					queried = #sections.prices.items
				end
				lookup = {
					providerPresent = true,
					queried = queried,
					cap = MAX_PRICE_ITEMS,
				}
			end
		end
	end
	snapshot.wealth = CollectWealth(sections.character, sections.equipment, sections.bags, bank, sections.prices)
	snapshot.priceCoverage = CollectPriceCoverage(
		sections.equipment,
		sections.bags,
		bank,
		sections.prices,
		lookup
	)
	if HuckAdvice ~= nil then
		snapshot.advice = HuckAdvice.Export(snapshot)
	end
	return snapshot, newCache, false, newRecipeCache
end

local function EnsureDB()
	if type(HuckDB) ~= "table" then
		HuckDB = {}
	end
	HuckDB.schemaVersion = SCHEMA_VERSION
	if type(HuckDB.history) ~= "table" then
		HuckDB.history = {}
	end
end

local function ShotsBlockCapture(trigger)
	if HuckShots == nil then
		return false
	end
	if HuckShots.IsRunning() ~= true and HuckShots.IsDemo() ~= true then
		return false
	end
	if trigger == "logout" or trigger == "reload" then
		return false
	end
	return true
end

local function Commit(snapshot, newCache, recipeCache)
	if type(snapshot) == "table" and snapshot.trigger == "demo" then
		return
	end
	if ShotsBlockCapture(snapshot and snapshot.trigger) then
		return
	end
	EnsureDB()
	if HuckLedgerCapture ~= nil then
		HuckLedgerCapture.Flush()
	end
	if HuckTelemetry ~= nil then
		HuckTelemetry.OnSnapshot(snapshot)
		snapshot.session = HuckTelemetry.ExportCheckpoint(snapshot.character, snapshot.client)
	end
	if HuckLedgerCapture ~= nil then
		snapshot.ledger = HuckLedgerCapture.Export(snapshot.character, snapshot.client)
	end
	if HuckLedger ~= nil and HuckLedger.BuildView ~= nil then
		local sessionIds = {}
		local telemetryRows = {}
		local periods = {}
		if HuckTelemetry ~= nil then
			if HuckTelemetry.SessionIds ~= nil then
				sessionIds = HuckTelemetry.SessionIds(snapshot.character, snapshot.client) or {}
			end
			if HuckTelemetry.LedgerRows ~= nil then
				telemetryRows = HuckTelemetry.LedgerRows(snapshot.character, snapshot.client) or {}
			end
		end
		if HuckLedgerCapture ~= nil and HuckLedgerCapture.Periods ~= nil then
			periods = HuckLedgerCapture.Periods(snapshot.character, snapshot.client) or {}
		end
		local captureRows = {}
		if type(snapshot.ledger) == "table" and type(snapshot.ledger.records) == "table" then
			captureRows = snapshot.ledger.records
		end
		snapshot.ledgerView = HuckLedger.BuildView({
			ledger = snapshot.ledger,
			checkpoint = snapshot.session,
			periods = periods,
			sessionIds = sessionIds,
			captureRows = captureRows,
			telemetryRows = telemetryRows,
			capturedAt = snapshot.capturedAt,
		})
	end
	snapshot = PackArray(snapshot)
	if newCache ~= nil then
		newCache = PackArray(newCache)
	end
	if recipeCache ~= nil then
		recipeCache = PackArray(recipeCache)
	end
	local history = HuckDB.history
	history[#history + 1] = snapshot
	while #history > MAX_HISTORY do
		table.remove(history, 1)
	end
	HuckDB.latest = snapshot
	HuckDB.schemaVersion = SCHEMA_VERSION
	if newCache ~= nil then
		HuckDB.bankCache = newCache
		if HuckLivePanel ~= nil and HuckLivePanel.OnBankUpdated ~= nil then
			HuckLivePanel.OnBankUpdated()
		end
	end
	if recipeCache ~= nil then
		HuckDB.recipeCache = recipeCache
	end
	HuckDB.lastError = nil
	if HuckShots ~= nil and (HuckShots.IsDemo() == true or HuckShots.IsRunning() == true) then
		return
	end
	if type(HuckCapture) ~= "table" or type(HuckCapture.view) ~= "table" then
		return
	end
	if HuckIdentity == nil or HuckIdentity.Same(HuckCapture.view.identity, snapshot.character) ~= true then
		return
	end
	if type(snapshot.bank) == "table" then
		HuckCapture.view.bank = { data = snapshot.bank }
	end
	HuckCapture.view.advice = snapshot.advice
end

local S = {
	epoch = 0,
	settleGen = 0,
	building = false,
	pendingReq = nil,
	combatFlag = false,
	bankOpen = false,
	bankOpenArmed = false,
	bankChangedArmed = false,
	bankOpenGen = 0,
	bankChangedGen = 0,
	tradeSkillOpen = false,
	tradeSkillArmed = false,
	tradeSkillGen = 0,
	reloadUi = false,
	settling = nil,
	lastPaidZone = nil,
}

local R = {}

HuckCapture._live = {
	settle = 0.25,
	cadence = 1.0,
	families = {
		bags = { confirmed = false, events = { "BAG_UPDATE", "BAG_UPDATE_DELAYED" } },
		equipment = { confirmed = false, events = { "PLAYER_EQUIPMENT_CHANGED" } },
		quests = {
			confirmed = false,
			events = { "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED" },
		},
		skills = { confirmed = false, events = { "SKILL_LINES_CHANGED", "CHAT_MSG_SKILL" } },
		rest = { confirmed = false, events = { "UPDATE_EXHAUSTION" } },
	},
	allReasons = { "wallet", "bags", "equipment", "quests", "skills", "rest" },
	reasonByEvent = {
		BAG_UPDATE = "bags",
		BAG_UPDATE_DELAYED = "bags",
		PLAYER_EQUIPMENT_CHANGED = "equipment",
		QUEST_LOG_UPDATE = "quests",
		QUEST_ACCEPTED = "quests",
		QUEST_TURNED_IN = "quests",
		QUEST_REMOVED = "quests",
		SKILL_LINES_CHANGED = "skills",
		CHAT_MSG_SKILL = "skills",
		UPDATE_EXHAUSTION = "rest",
	},
	epoch = 0,
	dirty = {},
	pending = nil,
	timerGen = 0,
	timerArmed = false,
	running = false,
	lastAt = nil,
	deferred = nil,
}

function R.PlayerInCombat()
	if type(UnitAffectingCombat) == "function" then
		local ok, value = pcall(UnitAffectingCombat, PLAYER)
		if ok and value == true and not HuckIdentity.IsSecret(value) and HuckIdentity.CanAccess(value) then
			return true
		end
	end
	return S.combatFlag
end

function R.InInstance()
	if type(IsInInstance) ~= "function" then
		return false
	end
	local ok, value = pcall(IsInInstance)
	if not ok or HuckIdentity.IsSecret(value) or not HuckIdentity.CanAccess(value) then
		return false
	end
	return value == true
end

function R.CurrentZone()
	if type(GetRealZoneText) ~= "function" then
		return nil
	end
	local ok, value = pcall(GetRealZoneText)
	if not ok then
		return nil
	end
	local stored = HuckIdentity.StoreValue(value)
	if type(stored) == "string" and stored ~= "" then
		return stored
	end
	return nil
end

function R.EnteringReason(isInitialLogin, isReloadingUi)
	if isInitialLogin then
		return "login"
	end
	if isReloadingUi then
		return "reload"
	end
	if R.InInstance() then
		return "instance"
	end
	return "zone"
end

function R.CancelQueued()
	S.epoch = S.epoch + 1
end

function R.After(delay, fn)
	local token = S.epoch
	local function run()
		if token ~= S.epoch then
			return
		end
		fn()
	end
	if C_Timer == nil or type(C_Timer.After) ~= "function" then
		run()
		return
	end
	C_Timer.After(delay, run)
end

HuckCapture._live.After = function(delay, fn)
	local token = HuckCapture._live.epoch
	local function run()
		if token ~= HuckCapture._live.epoch then
			return
		end
		fn()
	end
	if C_Timer == nil or type(C_Timer.After) ~= "function" then
		run()
		return
	end
	C_Timer.After(delay, run)
end

HuckCapture._live.Blocked = function()
	if ShotsBlockCapture("live") then
		return "shots"
	end
	if R.PlayerInCombat() then
		return "combat"
	end
	if S.building then
		return "snapshot"
	end
	return nil
end

HuckCapture._live.IdentityReadable = function(character)
	if type(character) ~= "table" or type(character.name) ~= "string" or character.name == "" then
		return false
	end
	local forms = HuckIdentity.RealmForms(character)
	return type(forms) == "table" and #forms > 0
end

HuckCapture._live.MarkDirty = function(reason)
	if reason == "all" then
		local i = 1
		while i <= #HuckCapture._live.allReasons do
			HuckCapture._live.dirty[HuckCapture._live.allReasons[i]] = true
			i = i + 1
		end
		HuckCapture._live.dirty.all = true
		return
	end
	if type(reason) == "string" then
		HuckCapture._live.dirty[reason] = true
	end
end

HuckCapture._live.CopyDirty = function()
	local copy = {}
	for key, value in pairs(HuckCapture._live.dirty) do
		copy[key] = value
	end
	return copy
end

HuckCapture._live.MergeReasons = function(reasons)
	if type(reasons) ~= "table" then
		return
	end
	local i = 1
	while i <= #reasons do
		HuckCapture._live.MarkDirty(reasons[i])
		i = i + 1
	end
end

HuckCapture._live.DirtyList = function()
	local list = {}
	local i = 1
	while i <= #HuckCapture._live.allReasons do
		local name = HuckCapture._live.allReasons[i]
		if HuckCapture._live.dirty[name] == true or HuckCapture._live.dirty.all == true then
			list[#list + 1] = name
		end
		i = i + 1
	end
	if HuckCapture._live.dirty.all == true then
		list[#list + 1] = "all"
	end
	return list
end

HuckCapture._live.SyncStatus = function()
	if HuckCapture == nil then
		return
	end
	HuckCapture.pending = HuckCapture._live.pending ~= nil or HuckCapture._live.timerArmed or HuckCapture._live.running
	HuckCapture.deferred = HuckCapture._live.deferred
	HuckCapture.dirty = HuckCapture._live.CopyDirty()
	HuckCapture.LIVE_SETTLE = HuckCapture._live.settle
	HuckCapture.LIVE_CADENCE = HuckCapture._live.cadence
	HuckCapture.LIVE_EVENT_FAMILIES = HuckCapture._live.families
end

HuckCapture._live.SetAdviceState = function(state)
	local view = HuckCapture and HuckCapture.view
	if type(view) == "table" then
		view.adviceState = state
	end
end

function HuckCapture._profession.SectionHasItems(section)
	if type(section) ~= "table" then
		return false
	end
	if section.scanned == true or section.fromCache == true then
		return true
	end
	if type(section.items) == "table" and #section.items > 0 then
		return true
	end
	return false
end

HuckCapture._live.Borrowed = function(name, character)
	local latestSection
	if type(HuckDB) == "table" and type(HuckDB.latest) == "table" then
		local latest = HuckDB.latest
		if HuckIdentity.Same(latest.character, character) and type(latest[name]) == "table" then
			latestSection = latest[name]
		end
	end
	local cacheSection
	if name == "bank" and type(HuckDB) == "table" and CacheMatches(HuckDB.bankCache, character) then
		cacheSection = HuckDB.bankCache
	end
	if name == "recipes" and type(HuckDB) == "table" and CacheMatches(HuckDB.recipeCache, character) then
		cacheSection = HuckDB.recipeCache
	end
	if name == "bank" or name == "recipes" then
		if HuckCapture._profession.SectionHasItems(cacheSection) and not HuckCapture._profession.SectionHasItems(latestSection) then
			return cacheSection
		end
	end
	if type(latestSection) == "table" then
		return latestSection
	end
	if type(cacheSection) == "table" then
		return cacheSection
	end
	local copied = CachedSection(name, character)
	if type(copied) == "table" then
		return copied
	end
	return nil
end

HuckCapture._live.AttachBorrowed = function(view, character)
	local bank = HuckCapture._live.Borrowed("bank", character)
	if type(bank) == "table" then
		view.bank = { data = bank }
	end
	local recipes = HuckCapture._live.Borrowed("recipes", character)
	if type(recipes) == "table" then
		view.recipes = { data = recipes }
	end
	if type(view.prices) ~= "table" then
		local prices = HuckCapture._live.Borrowed("prices", character)
		if type(prices) == "table" then
			view.prices = { data = prices }
		end
	end
end

HuckCapture._live.EnsureView = function(character)
	local view = HuckCapture.view
	if type(view) ~= "table" or not HuckIdentity.Same(view.identity, character) then
		view = {
			identity = {
				name = character.name,
				realm = character.realm,
				normalizedRealm = character.normalizedRealm,
				unitRealm = character.unitRealm,
			},
			captureKind = "live",
			adviceState = "ok",
		}
		HuckCapture.view = view
	end
	return view
end

HuckCapture._live.WealthCoverageOk = function(character, equipment, bags, equipmentCovered)
	if not HuckCapture._live.IdentityReadable(character) then
		return false
	end
	if type(bags) ~= "table" then
		return false
	end
	if bags.enumerated ~= true and not SectionIsLive("bags", bags) then
		return false
	end
	if equipmentCovered ~= true then
		return false
	end
	if type(equipment) ~= "table" then
		return false
	end
	return true
end

HuckCapture._live.StampSection = function(data, capturedAt, serverTime, state)
	return {
		data = data,
		capturedAt = capturedAt,
		serverTime = serverTime,
		state = state,
	}
end

HuckCapture._live.Derive = function(view)
	local selected = HuckCapture.Select()
	local snapshot = selected.snapshot
	local skillsData
	if type(view.skills) == "table" then
		skillsData = view.skills.data
	end
	local recipesData
	if type(view.recipes) == "table" then
		recipesData = view.recipes.data
	end
	if HuckCharacter ~= nil and HuckCharacter.Summarize ~= nil then
		view.professions = HuckCharacter.Summarize(skillsData, recipesData)
		if type(snapshot) == "table" then
			snapshot.professions = view.professions
		end
	end
	if HuckAdvice ~= nil and HuckAdvice.Compute ~= nil then
		view.advice = HuckAdvice.Compute(snapshot)
	end
end

HuckCapture._live.FailWealth = function(view)
	if type(view.wealthGroup) == "table" then
		if HuckCapture._live.deferred ~= nil then
			view.wealthGroup.state = "pending"
		else
			view.wealthGroup.state = "cached"
		end
		return
	end
	view.wealthGroup = { state = "unavailable" }
end

HuckCapture._live.Run = function(opts)
	opts = opts or {}
	HuckCapture._live.running = true
	HuckCapture._live.deferred = nil
	local dirty = HuckCapture._live.CopyDirty()
	HuckCapture._live.dirty = {}
	local client, capturedAt, serverTime = CollectClient()
	local character = CollectCharacter()
	if not HuckCapture._live.IdentityReadable(character) then
		if HuckCapture ~= nil then
			HuckCapture.Invalidate("identity")
		end
		HuckCapture._live.running = false
		HuckCapture._live.SyncStatus()
		return
	end
	local view = HuckCapture.view
	if type(view) == "table" and not HuckIdentity.Same(view.identity, character) then
		HuckCapture.Invalidate("identity")
		HuckCapture._live.running = false
		HuckCapture._live.SyncStatus()
		return
	end
	view = HuckCapture._live.EnsureView(character)
	view.client = client
	view.location = CollectLocation()
	HuckCapture._live.AttachBorrowed(view, character)
	local carry = dirty.wallet == true or dirty.bags == true or dirty.equipment == true or dirty.rest == true or dirty.all == true
	local inventoryIncomplete = false
	local liveEquipment
	local liveBags
	if carry then
		local equipment, equipmentCovered = CollectEquipment()
		local bags = CollectBags()
		liveEquipment = equipment
		liveBags = bags
		if not HuckCapture._live.WealthCoverageOk(character, equipment, bags, equipmentCovered) then
			inventoryIncomplete = true
			HuckCapture._live.FailWealth(view)
		end
	end
	local function quoteEquipmentBags()
		if inventoryIncomplete ~= true and liveEquipment ~= nil then
			return liveEquipment, liveBags
		end
		local group = view.wealthGroup
		if type(group) == "table" then
			return group.equipment, group.bags
		end
		return liveEquipment, liveBags
	end
	if opts.immediate == true and (dirty.all == true or carry) then
		local equipment, bags = quoteEquipmentBags()
		local bankData
		if type(view.bank) == "table" then
			bankData = view.bank.data
		end
		local recipesData
		if type(view.recipes) == "table" then
			recipesData = view.recipes.data
		end
		local prices, lookup = CollectPrices(equipment, bags, bankData, recipesData)
		if type(prices) == "table" then
			prices.cachedAt = capturedAt
			prices.cachedServerTime = serverTime
			prices.fromCache = false
			view.prices = {
				data = prices,
				lookup = lookup,
				coverage = CollectPriceCoverage(equipment, bags, bankData, prices, lookup),
			}
			-- Items the client had not loaded yet came back with no vendor
			-- price. The read itself asks the client to load them, so quote
			-- again shortly, a few times at most.
			local unread = 0
			if type(prices.items) == "table" then
				local n = 1
				while n <= #prices.items do
					if type(prices.items[n]) == "table" and prices.items[n].sellValueState == "missing" then
						unread = unread + 1
					end
					n = n + 1
				end
			end
			if unread == 0 then
				HuckCapture._live.sellRetries = 0
			elseif (HuckCapture._live.sellRetries or 0) < 3 then
				HuckCapture._live.sellRetries = (HuckCapture._live.sellRetries or 0) + 1
				local askedIn = HuckCapture._live.epoch
				R.After(2, function()
					if HuckCapture._live.epoch == askedIn then
						HuckCapture._live.Request({ "all" }, { immediate = true })
					end
				end)
			end
		end
	end
	if carry and inventoryIncomplete ~= true then
		local bankData
		if type(view.bank) == "table" then
			bankData = view.bank.data
		end
		local pricesData
		if type(view.prices) == "table" then
			pricesData = view.prices.data
		end
		local wealth = CollectWealth(character, liveEquipment, liveBags, bankData, pricesData)
		view.wealthGroup = {
			character = character,
			equipment = liveEquipment,
			bags = liveBags,
			wealth = wealth,
			capturedAt = capturedAt,
			serverTime = serverTime,
			state = "live",
		}
		view.capturedAt = capturedAt
		view.serverTime = serverTime
		HuckCapture.publishCount = (HuckCapture.publishCount or 0) + 1
	end
	if dirty.quests == true or dirty.all == true then
		local quests, questsCovered = CollectQuests()
		if questsCovered == true then
			view.quests = HuckCapture._live.StampSection(quests, capturedAt, serverTime, "live")
			view.capturedAt = capturedAt
			view.serverTime = serverTime
		elseif type(view.quests) == "table" then
			if HuckCapture._live.deferred ~= nil then
				view.quests.state = "pending"
			else
				view.quests.state = "cached"
			end
		end
	end
	if dirty.skills == true or dirty.all == true then
		local skills, skillsCovered = CollectSkills()
		if skillsCovered == true then
			view.skills = HuckCapture._live.StampSection(skills, capturedAt, serverTime, "live")
			view.capturedAt = capturedAt
			view.serverTime = serverTime
		elseif type(view.skills) == "table" then
			if HuckCapture._live.deferred ~= nil then
				view.skills.state = "pending"
			else
				view.skills.state = "cached"
			end
		end
	end
	if inventoryIncomplete then
		HuckCapture._live.SetAdviceState("retained")
	else
		HuckCapture._live.SetAdviceState("ok")
	end
	HuckCapture._live.Derive(view)
	HuckCapture._live.running = false
	if type(GetTime) == "function" then
		HuckCapture._live.lastAt = HuckIdentity.StoreValue(SafeCall(GetTime))
	end
	HuckCapture._live.SyncStatus()
	if HuckCapture._live.pending ~= nil then
		HuckCapture._live.TakePending()
	end
end

HuckCapture._live.ArmTimer = function(delay)
	HuckCapture._live.timerGen = HuckCapture._live.timerGen + 1
	local gen = HuckCapture._live.timerGen
	HuckCapture._live.timerArmed = true
	HuckCapture._live.SyncStatus()
	HuckCapture._live.After(delay, function()
		if gen ~= HuckCapture._live.timerGen then
			return
		end
		HuckCapture._live.timerArmed = false
		local blocked = HuckCapture._live.Blocked()
		if blocked ~= nil then
			HuckCapture._live.deferred = blocked
			HuckCapture._live.pending = { reasons = HuckCapture._live.DirtyList(), opts = {} }
			HuckCapture._live.SetAdviceState("retained")
			HuckCapture._live.SyncStatus()
			return
		end
		if type(HuckCapture._live.lastAt) == "number" and type(GetTime) == "function" then
			local now = HuckIdentity.StoreValue(SafeCall(GetTime))
			if type(now) == "number" and now - HuckCapture._live.lastAt < HuckCapture._live.cadence then
				HuckCapture._live.ArmTimer(HuckCapture._live.cadence - (now - HuckCapture._live.lastAt))
				return
			end
		end
		HuckCapture._live.Run({})
	end)
end

HuckCapture._live.Request = function(reasons, opts)
	opts = opts or {}
	HuckCapture._live.MergeReasons(reasons)
	if type(HuckCapture._live.pending) == "table" then
		HuckCapture._live.MergeReasons(HuckCapture._live.pending.reasons)
		if HuckCapture._live.pending.opts ~= nil and HuckCapture._live.pending.opts.immediate == true then
			opts.immediate = true
		end
	end
	local blocked = HuckCapture._live.Blocked()
	if blocked ~= nil then
		HuckCapture._live.deferred = blocked
		HuckCapture._live.pending = { reasons = HuckCapture._live.DirtyList(), opts = opts }
		if opts.immediate == true then
			HuckCapture._live.SetAdviceState("pending")
		else
			HuckCapture._live.SetAdviceState("retained")
		end
		HuckCapture._live.SyncStatus()
		return
	end
	if opts.immediate == true then
		HuckCapture._live.timerGen = HuckCapture._live.timerGen + 1
		HuckCapture._live.timerArmed = false
		if HuckCapture._live.running then
			HuckCapture._live.pending = { reasons = HuckCapture._live.DirtyList(), opts = opts }
			HuckCapture._live.SyncStatus()
			return
		end
		HuckCapture._live.pending = nil
		HuckCapture._live.Run(opts)
		return
	end
	if HuckCapture._live.running then
		HuckCapture._live.pending = { reasons = HuckCapture._live.DirtyList(), opts = opts }
		HuckCapture._live.SyncStatus()
		return
	end
	if HuckCapture._live.timerArmed ~= true then
		HuckCapture._live.ArmTimer(HuckCapture._live.settle)
	else
		HuckCapture._live.SyncStatus()
	end
end

HuckCapture._live.TakePending = function()
	if HuckCapture._live.pending == nil then
		return
	end
	local nextReq = HuckCapture._live.pending
	HuckCapture._live.pending = nil
	HuckCapture._live.deferred = nil
	HuckCapture._live.Request(nextReq.reasons, nextReq.opts or {})
end

HuckCapture._live.Seed = function(snapshot)
	local character = CollectCharacter()
	if not HuckCapture._live.IdentityReadable(character) then
		if HuckCapture ~= nil then
			HuckCapture.view = nil
		end
		HuckCapture._live.SyncStatus()
		return
	end
	local src = snapshot
	if type(src) ~= "table" or not HuckIdentity.Same(src.character, character) then
		if type(HuckDB) == "table" then
			src = HuckDB.latest
		else
			src = nil
		end
		if type(src) == "table" and not HuckIdentity.Same(src.character, character) then
			src = nil
		end
	end
	local view = HuckCapture._live.EnsureView(character)
	if type(src) == "table" then
		if type(src.character) == "table" then
			view.wealthGroup = {
				character = src.character,
				equipment = src.equipment,
				bags = src.bags,
				wealth = src.wealth,
				capturedAt = src.capturedAt,
				serverTime = src.serverTime,
				state = "cached",
			}
		end
		if type(src.quests) == "table" then
			view.quests = HuckCapture._live.StampSection(src.quests, src.capturedAt, src.serverTime, "cached")
		end
		if type(src.skills) == "table" then
			view.skills = HuckCapture._live.StampSection(src.skills, src.capturedAt, src.serverTime, "cached")
		end
		if type(src.bank) == "table" then
			view.bank = { data = src.bank }
		end
		if type(src.recipes) == "table" then
			view.recipes = { data = src.recipes }
		end
		if type(src.prices) == "table" then
			view.prices = { data = src.prices }
			if HuckAdvice ~= nil and type(HuckAdvice.RememberSellValues) == "function" then
				HuckAdvice.RememberSellValues(src.prices)
			end
		end
		view.professions = src.professions
		view.advice = src.advice
		view.client = src.client
		view.location = src.location
		view.capturedAt = src.capturedAt
		view.serverTime = src.serverTime
	end
	HuckCapture._live.sellRetries = 0
	HuckCapture._live.Request({ "all" }, { immediate = true })
end

HuckCapture._live.Invalidate = function()
	HuckCapture._live.epoch = HuckCapture._live.epoch + 1
	HuckCapture._live.pending = nil
	HuckCapture._live.dirty = {}
	HuckCapture._live.timerGen = HuckCapture._live.timerGen + 1
	HuckCapture._live.timerArmed = false
	HuckCapture._live.running = false
	HuckCapture._live.lastAt = nil
	HuckCapture._live.deferred = nil
	if HuckCapture ~= nil then
		HuckCapture.view = nil
		HuckCapture.pending = false
		HuckCapture.deferred = nil
		HuckCapture.dirty = {}
	end
end

if HuckCapture ~= nil then
	HuckCapture.LIVE_SETTLE = HuckCapture._live.settle
	HuckCapture.LIVE_CADENCE = HuckCapture._live.cadence
	HuckCapture.LIVE_EVENT_FAMILIES = HuckCapture._live.families
	HuckCapture.Request = HuckCapture._live.Request
	HuckCapture.Seed = HuckCapture._live.Seed
	HuckCapture.Invalidate = HuckCapture._live.Invalidate
	function HuckCapture.SetFamilyEnabled(name, on)
		local family = HuckCapture._live.families[name]
		if type(family) ~= "table" then
			return
		end
		family.confirmed = on == true
		local owner = HuckCapture._live.frame
		if owner == nil then
			return
		end
		local i = 1
		while i <= #family.events do
			local eventName = family.events[i]
			if family.confirmed then
				HuckIdentity.RegisterEvent(owner, eventName)
			elseif type(owner.UnregisterEvent) == "function" then
				pcall(owner.UnregisterEvent, owner, eventName)
			end
			i = i + 1
		end
	end
end

function R.TakePending()
	if S.pendingReq == nil then
		return
	end
	local nextReq = S.pendingReq
	S.pendingReq = nil
	R.RequestSnapshot(nextReq.trigger, nextReq.opts)
end

function R.RequestSnapshot(trigger, opts)
	opts = opts or {}
	if ShotsBlockCapture(trigger) then
		return
	end
	if R.PlayerInCombat() and not opts.allowInCombat then
		S.pendingReq = { trigger = trigger, opts = opts }
		return
	end
	if S.building then
		S.pendingReq = { trigger = trigger, opts = opts }
		return
	end
	if (trigger == "bank_open" or trigger == "bank_changed") and not S.bankOpen then
		return
	end
	if trigger == "trade_skill" and not S.tradeSkillOpen and not HuckCapture._profession.craftOpen then
		return
	end
	local runOpts = {
		bankIsOpen = S.bankOpen and true or false,
		tradeSkillOpen = (S.tradeSkillOpen or HuckCapture._profession.craftOpen) and true or false,
	}
	S.building = true
	local ok, err = pcall(function()
		local snapshot, newCache, skip, recipeCache = BuildSnapshot(trigger, runOpts)
		if skip then
			return
		end
		Commit(snapshot, newCache, recipeCache)
	end)
	S.building = false
	if not ok then
		EnsureDB()
		HuckDB.lastError = tostring(err)
	elseif trigger == "slash" then
		S.pendingReq = nil
		sessionCache.slashReload = true
		if HuckTelemetry ~= nil then
			HuckTelemetry.OnSlashReload()
		end
		pcall(print, "Huck snapshot saved. Reloading UI.")
		pcall(ReloadUI)
		-- The client refuses a reload that does not come from a key press (a
		-- snapshot queued until combat ended). If this still runs, no reload
		-- happened, and the next logout must save its snapshot as usual.
		R.After(3, function()
			sessionCache.slashReload = nil
			S.reloadUi = false
		end)
	end
	if ok then
		S.lastPaidZone = R.CurrentZone()
	end
	if HuckCapture ~= nil and HuckCapture._live ~= nil then
		HuckCapture._live.TakePending()
	end
	R.TakePending()
end

function R.ClearSettle()
	S.settleGen = S.settleGen + 1
	S.settling = nil
end

function R.ArmSettle(reason)
	R.ClearSettle()
	local gen = S.settleGen
	S.settling = {
		reason = reason,
		seenZone = R.CurrentZone(),
	}
	R.After(ZONE_SETTLE, function()
		if gen ~= S.settleGen or S.settling == nil then
			return
		end
		local trigger = S.settling.reason
		S.settling = nil
		R.RequestSnapshot(trigger)
	end)
end

function R.OnEntering(isInitialLogin, isReloadingUi)
	if HuckItemMetadata ~= nil then
		HuckItemMetadata.NoteIdentity(CollectCharacter())
	end
	RefreshSessionCache()
	if HuckLedgerCapture ~= nil then
		HuckLedgerCapture.Flush()
	end
	if HuckTelemetry ~= nil then
		HuckTelemetry.OnEntering(isInitialLogin, isReloadingUi, CollectCharacter(), CollectClient(), CollectLocation())
	end
	if HuckCapture ~= nil and HuckCapture.Seed ~= nil then
		local latest
		if type(HuckDB) == "table" then
			latest = HuckDB.latest
		end
		HuckCapture.Seed(latest)
	end
	if (isInitialLogin or isReloadingUi) and HuckTheme ~= nil and type(HuckTheme.LoadPreferences) == "function" then
		HuckTheme.LoadPreferences()
	end
	if HuckLivePanel ~= nil and HuckLivePanel.OnEntering ~= nil then
		HuckLivePanel.OnEntering(isInitialLogin, isReloadingUi)
	end
	if HuckDashboard ~= nil and HuckDashboard.OnEntering ~= nil then
		HuckDashboard.OnEntering(isInitialLogin, isReloadingUi)
	end
	R.ArmSettle(R.EnteringReason(isInitialLogin, isReloadingUi))
end

function R.OnLogout()
	if HuckLivePanel ~= nil and HuckLivePanel.OnLogout ~= nil then
		HuckLivePanel.OnLogout()
	end
	R.CancelQueued()
	R.ClearSettle()
	if HuckCapture ~= nil and HuckCapture.Invalidate ~= nil then
		HuckCapture.Invalidate("logout")
	end
	S.bankOpenArmed = false
	S.bankChangedArmed = false
	S.tradeSkillArmed = false
	S.pendingReq = nil
	if HuckLedgerCapture ~= nil then
		HuckLedgerCapture.Flush()
	end
	if sessionCache.slashReload then
		if HuckTelemetry ~= nil then
			HuckTelemetry.OnLogout(true, CollectCharacter(), CollectClient(), CollectLocation())
		end
		sessionCache.slashReload = nil
		S.reloadUi = false
		S.bankOpen = false
		return
	end
	if HuckTelemetry ~= nil then
		HuckTelemetry.OnLogout(S.reloadUi == true, CollectCharacter(), CollectClient(), CollectLocation())
	end
	local trigger = "logout"
	if S.reloadUi then
		trigger = "reload"
	end
	S.reloadUi = false
	R.RequestSnapshot(trigger, { force = true, allowInCombat = true })
	S.bankOpen = false
end

function R.OnZone()
	local zone = R.CurrentZone()
	if S.settling ~= nil then
		if zone ~= nil and zone ~= S.settling.seenZone then
			local trigger = S.settling.reason
			R.ClearSettle()
			R.RequestSnapshot(trigger)
		end
		return
	end
	if zone ~= nil and zone == S.lastPaidZone then
		return
	end
	R.After(ZONE_DELAY, function()
		local trigger = "zone"
		if R.InInstance() then
			trigger = "instance"
		end
		R.RequestSnapshot(trigger)
	end)
end

function R.DropQueuedBank()
	if S.pendingReq == nil then
		return
	end
	local queued = S.pendingReq.trigger
	if queued == "bank_open" or queued == "bank_changed" then
		S.pendingReq = nil
	end
end

function R.FlushBank()
	if not S.bankOpen then
		return
	end
	local trigger
	if S.bankChangedArmed then
		trigger = "bank_changed"
	elseif S.bankOpenArmed then
		trigger = "bank_open"
	elseif S.pendingReq ~= nil then
		local queued = S.pendingReq.trigger
		if queued == "bank_open" or queued == "bank_changed" then
			trigger = queued
		end
	end
	S.bankOpenArmed = false
	S.bankChangedArmed = false
	S.bankOpenGen = S.bankOpenGen + 1
	S.bankChangedGen = S.bankChangedGen + 1
	R.DropQueuedBank()
	if trigger == nil then
		return
	end
	R.RequestSnapshot(trigger, { force = true, allowInCombat = true })
end

function R.OnBankOpened()
	S.bankOpen = true
	S.bankOpenArmed = true
	S.bankOpenGen = S.bankOpenGen + 1
	local gen = S.bankOpenGen
	R.After(BANK_OPEN_DELAY, function()
		if gen ~= S.bankOpenGen or not S.bankOpen or not S.bankOpenArmed then
			return
		end
		S.bankOpenArmed = false
		R.RequestSnapshot("bank_open")
	end)
end

function R.OnBankClosed()
	R.FlushBank()
	S.bankOpen = false
end

function R.OnBankSlots()
	if not S.bankOpen or S.bankChangedArmed then
		return
	end
	S.bankChangedArmed = true
	S.bankChangedGen = S.bankChangedGen + 1
	local gen = S.bankChangedGen
	R.After(BANK_CHANGED_DELAY, function()
		if gen ~= S.bankChangedGen or not S.bankChangedArmed then
			return
		end
		S.bankChangedArmed = false
		if not S.bankOpen then
			return
		end
		R.RequestSnapshot("bank_changed")
	end)
end

function R.DropQueuedTradeSkill()
	if S.pendingReq == nil then
		return
	end
	if S.pendingReq.trigger == "trade_skill" then
		S.pendingReq = nil
	end
end

function HuckCapture._profession.ProfessionWindowOpen()
	return S.tradeSkillOpen == true or HuckCapture._profession.craftOpen == true
end

function HuckCapture._profession.ProfessionReadyNow()
	if S.tradeSkillOpen == true and TradeSkillIsOpen(false) then
		return true
	end
	if HuckCapture._profession.craftOpen == true and type(GetNumCrafts) == "function" then
		local num = HuckIdentity.StoreValue(SafeCall(GetNumCrafts))
		if type(num) == "number" and num > 0 then
			return true
		end
	end
	return false
end

function HuckCapture._profession.CaptureExpectedProfession(kind)
	HuckCapture._profession.kind = kind
	local name, id = HuckCapture._profession.ProfessionInfoForKind(kind)
	HuckCapture._profession.expectedName = name
	HuckCapture._profession.expectedId = id
end

function HuckCapture._profession.ArmProfessionScan()
	S.tradeSkillArmed = true
	S.tradeSkillGen = S.tradeSkillGen + 1
	local gen = S.tradeSkillGen
	R.After(TRADE_SKILL_OPEN_DELAY, function()
		if gen ~= S.tradeSkillGen or not HuckCapture._profession.ProfessionWindowOpen() or not S.tradeSkillArmed then
			return
		end
		if HuckCapture._profession.ProfessionReadyNow() ~= true then
			return
		end
		S.tradeSkillArmed = false
		R.RequestSnapshot("trade_skill")
	end)
end

function R.FlushTradeSkill()
	if not HuckCapture._profession.ProfessionWindowOpen() then
		return
	end
	local trigger
	if S.tradeSkillArmed then
		trigger = "trade_skill"
	elseif S.pendingReq ~= nil and S.pendingReq.trigger == "trade_skill" then
		trigger = "trade_skill"
	end
	S.tradeSkillArmed = false
	S.tradeSkillGen = S.tradeSkillGen + 1
	R.DropQueuedTradeSkill()
	if trigger == nil then
		return
	end
	if HuckCapture._profession.ProfessionReadyNow() ~= true then
		return
	end
	R.RequestSnapshot("trade_skill", { force = true, allowInCombat = true })
end

function R.OnTradeSkillShow()
	S.tradeSkillOpen = true
	HuckCapture._profession.CaptureExpectedProfession("trade")
	HuckCapture._profession.ArmProfessionScan()
end

function R.OnTradeSkillClose()
	R.FlushTradeSkill()
	S.tradeSkillOpen = false
	if HuckCapture._profession.craftOpen == true then
		HuckCapture._profession.CaptureExpectedProfession("craft")
	else
		HuckCapture._profession.kind = nil
		HuckCapture._profession.expectedName = nil
		HuckCapture._profession.expectedId = nil
	end
end

function HuckCapture._profession.OnCraftShow()
	HuckCapture._profession.craftOpen = true
	HuckCapture._profession.CaptureExpectedProfession("craft")
	HuckCapture._profession.ArmProfessionScan()
end

function HuckCapture._profession.OnCraftClose()
	R.FlushTradeSkill()
	HuckCapture._profession.craftOpen = false
	if S.tradeSkillOpen == true then
		HuckCapture._profession.CaptureExpectedProfession("trade")
	else
		HuckCapture._profession.kind = nil
		HuckCapture._profession.expectedName = nil
		HuckCapture._profession.expectedId = nil
	end
end

function HuckCapture._profession.OnProfessionDataChanged()
	if not HuckCapture._profession.ProfessionWindowOpen() then
		return
	end
	if HuckCapture._profession.ProfessionReadyNow() ~= true then
		return
	end
	HuckCapture._profession.ArmProfessionScan()
end

function HuckCapture._profession.OnTradeSkillSourceChanged()
	if not HuckCapture._profession.ProfessionWindowOpen() then
		return
	end
	local kind = HuckCapture._profession.kind
	if kind == nil then
		if HuckCapture._profession.craftOpen == true then
			kind = "craft"
		else
			kind = "trade"
		end
	end
	HuckCapture._profession.CaptureExpectedProfession(kind)
	if HuckCapture._profession.ProfessionReadyNow() ~= true then
		return
	end
	HuckCapture._profession.ArmProfessionScan()
end

function R.OnRegenDisabled()
	S.combatFlag = true
end

function R.OnRegenEnabled()
	S.combatFlag = false
	HuckCapture._live.TakePending()
	R.TakePending()
end

local handlers = {
	PLAYER_LOGIN = function()
		if HuckTheme ~= nil and type(HuckTheme.LoadPreferences) == "function" then
			HuckTheme.LoadPreferences()
		end
		if sessionCache.migrationHintPrinted then
			return
		end
		if type(HuckDB) == "table" and type(HuckDB.latest) == "table" then
			return
		end
		sessionCache.migrationHintPrinted = true
		pcall(print, "Huck: no saved data yet. If you used ForeverCompanion, quit WoW and run the migration in the README.")
	end,
	PLAYER_ENTERING_WORLD = R.OnEntering,
	PLAYER_LOGOUT = R.OnLogout,
	PLAYER_MONEY = function()
		local character, client, location = CollectCharacter(), CollectClient(), CollectLocation()
		if HuckTelemetry ~= nil then
			HuckTelemetry.OnMoney(character, client, location)
		end
		if HuckLedgerCapture ~= nil then
			HuckLedgerCapture.OnMoney(character, client)
		end
		if HuckCapture ~= nil then
			HuckCapture.Request({ "wallet" })
		end
	end,
	PLAYER_XP_UPDATE = function()
		if HuckTelemetry ~= nil then
			HuckTelemetry.OnXP(CollectCharacter(), CollectClient(), CollectLocation(), "PLAYER_XP_UPDATE")
		end
		if HuckCapture ~= nil then
			HuckCapture.Request({ "wallet" })
		end
	end,
	PLAYER_LEVEL_UP = function(eventLevel)
		if HuckTelemetry ~= nil then
			HuckTelemetry.OnXP(CollectCharacter(), CollectClient(), CollectLocation(), "PLAYER_LEVEL_UP", eventLevel)
		end
		if HuckCapture ~= nil then
			HuckCapture.Request({ "wallet" })
		end
	end,
	ZONE_CHANGED_NEW_AREA = R.OnZone,
	BANKFRAME_OPENED = R.OnBankOpened,
	BANKFRAME_CLOSED = R.OnBankClosed,
	PLAYERBANKSLOTS_CHANGED = R.OnBankSlots,
	BANK_TABS_CHANGED = R.OnBankSlots,
	TRADE_SKILL_SHOW = R.OnTradeSkillShow,
	TRADE_SKILL_CLOSE = R.OnTradeSkillClose,
	TRADE_SKILL_UPDATE = HuckCapture._profession.OnProfessionDataChanged,
	CRAFT_SHOW = HuckCapture._profession.OnCraftShow,
	CRAFT_CLOSE = HuckCapture._profession.OnCraftClose,
	CRAFT_UPDATE = HuckCapture._profession.OnProfessionDataChanged,
	TRADESKILL_DATA_SOURCE_CHANGED = HuckCapture._profession.OnTradeSkillSourceChanged,
	PLAYER_REGEN_DISABLED = R.OnRegenDisabled,
	PLAYER_REGEN_ENABLED = R.OnRegenEnabled,
}

local frame = CreateFrame("Frame")
for eventName in pairs(handlers) do
	HuckIdentity.RegisterEvent(frame, eventName)
end
if HuckCapture ~= nil and HuckCapture._live ~= nil then
	HuckCapture._live.frame = frame
end
frame:SetScript("OnEvent", function(_, event, ...)
	local handler = handlers[event]
	if handler then
		handler(...)
	end
	if HuckCapture == nil or HuckCapture._live == nil then
		return
	end
	local reason = HuckCapture._live.reasonByEvent[event]
	if type(reason) ~= "string" then
		return
	end
	local family = HuckCapture._live.families[reason]
	if type(family) ~= "table" or family.confirmed ~= true then
		return
	end
	HuckCapture.Request({ reason })
end)

frame.PrintHelp = function()
	pcall(print, "Huck:")
	pcall(print, "  /huck          snapshot and reload to save data")
	pcall(print, "  /huck show     open the dashboard without a snapshot or reload")
	pcall(print, "  /huck minimap  hide or restore the minimap button")
	pcall(print, "  /huck panel    toggle the live panel (show|hide|reset|scale <80-120>)")
	pcall(print, "  /huck remind   toggle a chat hint after an Auctionator scan (off by default)")
	pcall(print, "  /huck help     this list")
	pcall(print, "  /huck help dev  developer and self-check commands")
	pcall(print, "  AH prices 7 days or older are stale. Unknown age is separate. Scan nudges are advice only.")
	pcall(print, "  Advice is on demand (open the tab or Recalculate). Recalculate requests the shared live refresh. It does not snapshot or reload.")
end

frame.PrintDevHelp = function()
	pcall(print, "Huck (dev):")
	pcall(print, "  /huck shots    screenshot each tab for eval, then reload")
	pcall(print, "  /huck shots demo  same with bundled sample data (never exported)")
	pcall(print, "  /huck shots themes [demo]  screenshot every theme (full, settings, collapsed)")
	pcall(print, "  /huck shots theme <id> [demo]  screenshot one theme")
	pcall(print, "  /huck selfcheck  check the open Huck windows for overlapping or cut-off text")
	pcall(print, "  /huck selfcheck all  the same for every tab")
	pcall(print, "  /huck selfcheck fonts  measure client font metrics for layout checks")
	pcall(print, "  /huck debug    texture wrap and 1024 support")
	pcall(print, "  /huck debug tooltip  which tooltip lookup returned nil")
end

frame.RemindEnabled = function()
	return type(HuckDB) == "table" and HuckDB.remindAfterScan == true
end

frame.MaybeRemindAfterScan = function()
	if not frame.RemindEnabled() then
		return
	end
	pcall(print, "Huck: Auctionator scan finished. Type /huck to save a fresh snapshot.")
end

frame.RegisterAuctionatorRemind = function()
	if frame.auctionatorRemindRegistered then
		return true
	end
	local ok = pcall(function()
		local auctionator = ReadGlobal("Auctionator")
		if type(auctionator) ~= "table" then
			error("Auctionator missing")
		end
		local eventBus = auctionator.EventBus
		if type(eventBus) ~= "table" or type(eventBus.Register) ~= "function" then
			error("EventBus missing")
		end
		local fullScan = auctionator.FullScan
		if type(fullScan) ~= "table" or type(fullScan.Events) ~= "table" then
			error("FullScan missing")
		end
		local eventName = fullScan.Events.ScanComplete
		if eventName == nil then
			error("ScanComplete missing")
		end
		local listener = {}
		function listener:ReceiveEvent()
			frame.MaybeRemindAfterScan()
			if HuckCapture ~= nil and HuckCapture.Request ~= nil then
				HuckCapture.Request({ "all" }, { immediate = true })
			end
			if HuckDashboard ~= nil and HuckDashboard.Refresh ~= nil then
				HuckDashboard.Refresh()
			elseif HuckItems ~= nil then
				HuckItems.Refresh()
			end
		end
		eventBus:Register(listener, { eventName })
	end)
	if ok then
		frame.auctionatorRemindRegistered = true
	end
	return ok
end

_G.SLASH_HUCK1 = "/huck"
;(function()
	if type(_G) ~= "table" then
		return
	end
	for name, value in pairs(_G) do
		if type(name) == "string" and string.match(name, "^SLASH_") and type(value) == "string" and string.lower(value) == "/fc" then
			return
		end
	end
	_G.SLASH_HUCK2 = "/fc"
end)()
if type(SlashCmdList) ~= "table" then
	SlashCmdList = {}
end
SlashCmdList.HUCK = function(msg)
	local text = msg
	if type(text) ~= "string" then
		text = ""
	end
	local command = string.lower((string.match(text, "^%s*(.-)%s*$")) or "")
	if command == "help" then
		frame.PrintHelp()
		return
	end
	if command == "help dev" then
		frame.PrintDevHelp()
		return
	end
	if command == "show" then
		if HuckDashboard ~= nil then
			HuckDashboard.Show()
		end
		return
	end
	if command == "minimap" then
		if HuckDashboard ~= nil then
			HuckDashboard.ToggleMinimap()
		end
		return
	end
	local verb, rest = string.match(command, "^(%S+)%s*(.-)%s*$")
	if verb == "panel" then
		if HuckLivePanel == nil then
			return
		end
		if rest == "" then
			HuckLivePanel.Toggle()
			return
		end
		if rest == "show" then
			HuckLivePanel.Show()
			return
		end
		if rest == "hide" then
			HuckLivePanel.Hide({ persist = true })
			return
		end
		if rest == "reset" then
			HuckLivePanel.Reset()
			return
		end
		local pct = string.match(rest, "^scale%s+(%d+)$")
		if pct ~= nil then
			local n = tonumber(pct)
			if n == 80 or n == 90 or n == 100 or n == 110 or n == 120 then
				HuckLivePanel.SetScale(n / 100)
				return
			end
		end
		pcall(print, "Unknown command. Type /huck help")
		frame.PrintHelp()
		return
	end
	if verb == "selfcheck" then
		if HuckSelfCheck == nil or HuckSelfCheck.Slash(rest) ~= true then
			pcall(print, "Unknown command. Type /huck help")
			frame.PrintHelp()
		end
		return
	end
	if verb == "shots" then
		if HuckShots == nil or HuckShots.Slash(rest) ~= true then
			pcall(print, "Unknown command. Type /huck help")
			frame.PrintHelp()
		end
		return
	end
	if verb == "debug" then
		if rest == "tooltip" then
			if HuckTooltip ~= nil and type(HuckTooltip.Debug) == "function" then
				HuckTooltip.Debug()
			else
				pcall(print, "Huck debug: tooltip module is not loaded")
			end
			return
		end
		if rest ~= "" then
			pcall(print, "Unknown command. Type /huck help")
			frame.PrintHelp()
			return
		end
		if HuckTextureFit == nil then
			pcall(print, "Huck debug: TextureFit is not loaded")
			return
		end
		local caps = HuckTextureFit.Caps()
		pcall(print, HuckTextureFit.DebugLine(caps))
		return
	end
	if command == "remind" then
		EnsureDB()
		HuckDB.remindAfterScan = not frame.RemindEnabled()
		if HuckDB.remindAfterScan then
			if frame.RegisterAuctionatorRemind() then
				pcall(print, "Huck: Auctionator scan reminder on. Chat will suggest /huck after a full scan.")
			else
				pcall(print, "Huck: Auctionator scan reminder on, but Auctionator is not loaded.")
			end
			return
		end
		pcall(print, "Huck: Auctionator scan reminder off.")
		return
	end
	if command ~= "" then
		pcall(print, "Unknown command. Type /huck help")
		frame.PrintHelp()
		return
	end
	R.RequestSnapshot("slash", { force = true })
end

frame.RegisterAuctionatorRemind()
if HuckCapture ~= nil then
	HuckCapture.WatchAuctionatorScan = frame.RegisterAuctionatorRemind
end

if HuckItemMetadata ~= nil then
	HuckItemMetadata.SetSessionCache(function()
		return sessionCache
	end)
end

if HuckDashboard ~= nil then
	HuckDashboard.Init()
end

if HuckShots ~= nil then
	HuckShots.Init()
end

if type(hooksecurefunc) == "function" then
	pcall(hooksecurefunc, "ReloadUI", function()
		S.reloadUi = true
		if HuckTelemetry ~= nil then
			HuckTelemetry.OnSlashReload()
		end
	end)
end
