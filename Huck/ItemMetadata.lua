-- Forever uses C_Item.* and GET_ITEM_INFO_RECEIVED, not global GetItemInfo.

local MAX_REQUESTS = 20
local PLAYER = "player"

local scanGeneration = 0
local requestCount = 0
local pendingIds = {}
local liveRows = {}
local scanName = nil
local scanRealm = nil
local sessionCacheProvider = nil
local frame

local function SafeCall(fn, ...)
	if type(fn) ~= "function" then
		return
	end
	local packed = { pcall(fn, ...) }
	if packed[1] ~= true then
		return
	end
	return packed[2],
		packed[3],
		packed[4],
		packed[5],
		packed[6],
		packed[7],
		packed[8],
		packed[9],
		packed[10],
		packed[11],
		packed[12],
		packed[13],
		packed[14],
		packed[15]
end

local function PackCall(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	return { SafeCall(fn, ...) }
end

local function Put(dest, key, value)
	if type(dest) ~= "table" then
		return
	end
	if value ~= nil then
		dest[key] = value
	end
end

local function SkillRequired(itemLevel)
	if type(itemLevel) ~= "number" then
		return nil
	end
	local lib = HuckDisenchantTable
	if type(lib) == "table" and type(lib.SkillRequired) == "function" then
		local required = lib.SkillRequired(itemLevel)
		if type(required) == "number" then
			return required
		end
	end
	if itemLevel <= 20 then
		return 1
	end
	return 25 * math.ceil((itemLevel - 20) / 5)
end

local function ItemIdFrom(value)
	local stored = HuckIdentity.StoreValue(value)
	if type(stored) == "number" then
		return stored
	end
	if type(stored) == "string" then
		local id = tonumber(string.match(stored, "item:(%d+)"))
		if type(id) == "number" then
			return id
		end
	end
	return nil
end

local function CachedById(itemId)
	if not (C_Item and type(C_Item.IsItemDataCachedByID) == "function") then
		return nil
	end
	if type(itemId) ~= "number" then
		return nil
	end
	local cached = HuckIdentity.StoreValue(SafeCall(C_Item.IsItemDataCachedByID, itemId))
	if cached == true then
		return true
	end
	if cached == false then
		return false
	end
	return nil
end

local function RequestLoad(itemId)
	if type(itemId) ~= "number" then
		return
	end
	if requestCount >= MAX_REQUESTS then
		return
	end
	if pendingIds[itemId] == true then
		return
	end
	if not (C_Item and type(C_Item.RequestLoadItemDataByID) == "function") then
		return
	end
	pendingIds[itemId] = true
	requestCount = requestCount + 1
	SafeCall(C_Item.RequestLoadItemDataByID, itemId)
end

local function CreateBagLocation(bag, slot)
	if not (ItemLocation and type(ItemLocation.CreateFromBagAndSlot) == "function") then
		return nil
	end
	if type(bag) ~= "number" or type(slot) ~= "number" then
		return nil
	end
	return SafeCall(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
end

local function CreateEquipLocation(slot)
	if not (ItemLocation and type(ItemLocation.CreateFromEquipmentSlot) == "function") then
		return nil
	end
	if type(slot) ~= "number" then
		return nil
	end
	return SafeCall(ItemLocation.CreateFromEquipmentSlot, ItemLocation, slot)
end

local function ContainerItemId(bag, slot)
	if not (C_Container and type(C_Container.GetContainerItemInfo) == "function") then
		return nil
	end
	if type(bag) ~= "number" or type(slot) ~= "number" then
		return nil
	end
	local info = SafeCall(C_Container.GetContainerItemInfo, bag, slot)
	if type(info) ~= "table" or not HuckIdentity.CanAccessTable(info) then
		return nil
	end
	return HuckIdentity.StoreValue(info.itemID)
end

local function EquippedItemId(slot)
	if type(slot) ~= "number" or type(GetInventoryItemLink) ~= "function" then
		return nil
	end
	local link = HuckIdentity.StoreValue(SafeCall(GetInventoryItemLink, PLAYER, slot))
	local itemId = ItemIdFrom(link)
	if type(itemId) == "number" then
		return itemId
	end
	if C_Item and type(C_Item.GetItemInfoInstant) == "function" and type(link) == "string" then
		return HuckIdentity.StoreValue(SafeCall(C_Item.GetItemInfoInstant, link))
	end
	return nil
end

local function LocationStillHolds(row, loc)
	if type(row) ~= "table" or type(row.itemId) ~= "number" then
		return false
	end
	if type(loc) == "table" and type(loc.bag) == "number" and type(loc.slot) == "number" then
		return ContainerItemId(loc.bag, loc.slot) == row.itemId
	end
	if type(loc) == "table" and type(loc.equipmentSlot) == "number" then
		return EquippedItemId(loc.equipmentSlot) == row.itemId
	end
	return false
end

local function ItemLocationFrom(row, loc)
	if type(loc) ~= "table" then
		loc = {}
	end
	local bag = loc.bag
	if type(bag) ~= "number" and type(row) == "table" then
		bag = row.bag
	end
	local slot = loc.slot
	if type(slot) ~= "number" and type(row) == "table" then
		slot = row.slot
	end
	local equipmentSlot = loc.equipmentSlot
	if type(bag) == "number" then
		equipmentSlot = nil
	elseif type(equipmentSlot) ~= "number" and type(row) == "table" and type(row.bag) ~= "number" then
		equipmentSlot = row.slot
	end
	local resolved = { bag = bag, slot = slot, equipmentSlot = equipmentSlot }
	if not LocationStillHolds(row, resolved) then
		return nil, resolved
	end
	if type(bag) == "number" and type(slot) == "number" then
		return CreateBagLocation(bag, slot), resolved
	end
	if type(equipmentSlot) == "number" then
		return CreateEquipLocation(equipmentSlot), resolved
	end
	return nil, resolved
end

local function ReadItemInfo(itemId, link, itemLoc)
	local info = PackCall(GetItemInfo, itemId or link)
	if info == nil and C_Item and type(C_Item.GetItemInfo) == "function" then
		info = PackCall(C_Item.GetItemInfo, itemId or link)
	end
	info = info or {}
	local name = info[1]
	local quality = info[3]
	local itemLevel = info[4]
	local fromItemInfo = name ~= nil or type(quality) == "number" or type(itemLevel) == "number"
	local classID = info[12]
	local subclassID = info[13]
	local bindType = info[14]
	local equipLoc = info[9]
	local instant = PackCall(GetItemInfoInstant, itemId or link)
	if instant == nil and C_Item and type(C_Item.GetItemInfoInstant) == "function" then
		instant = PackCall(C_Item.GetItemInfoInstant, link or itemId)
	end
	if type(instant) == "table" then
		if type(itemId) ~= "number" then
			itemId = HuckIdentity.StoreValue(instant[1])
		end
		if type(classID) ~= "number" then
			classID = HuckIdentity.StoreValue(instant[6])
		end
		if type(subclassID) ~= "number" then
			subclassID = HuckIdentity.StoreValue(instant[7])
		end
		if type(equipLoc) ~= "string" and type(equipLoc) ~= "number" then
			equipLoc = HuckIdentity.StoreValue(instant[4])
		end
	end
	if type(itemLevel) ~= "number" then
		local detailed = PackCall(GetDetailedItemLevelInfo, itemId or link)
		if type(detailed) == "table" then
			itemLevel = detailed[1]
		end
	end
	if type(itemLevel) ~= "number" and itemLoc ~= nil and C_Item and type(C_Item.GetCurrentItemLevel) == "function" then
		itemLevel = HuckIdentity.StoreValue(SafeCall(C_Item.GetCurrentItemLevel, itemLoc))
	end
	if type(quality) ~= "number" and C_Item and type(C_Item.GetItemQualityByID) == "function" and type(itemId) == "number" then
		quality = HuckIdentity.StoreValue(SafeCall(C_Item.GetItemQualityByID, itemId))
	end
	if (type(equipLoc) ~= "string" and type(equipLoc) ~= "number")
		and C_Item
		and type(C_Item.GetItemInventoryTypeByID) == "function"
		and type(itemId) == "number"
	then
		equipLoc = HuckIdentity.StoreValue(SafeCall(C_Item.GetItemInventoryTypeByID, itemId))
	end
	return {
		itemId = itemId,
		quality = HuckIdentity.StoreValue(quality),
		itemLevel = HuckIdentity.StoreValue(itemLevel),
		classID = HuckIdentity.StoreValue(classID),
		subclassID = HuckIdentity.StoreValue(subclassID),
		inventoryType = HuckIdentity.StoreValue(equipLoc),
		bindType = HuckIdentity.StoreValue(bindType),
		fromItemInfo = fromItemInfo,
	}
end

local function ApplyFields(row, info, ready, failed, failReason)
	if type(row) ~= "table" or type(info) ~= "table" then
		return
	end
	if type(info.quality) == "number" then
		row.quality = info.quality
	end
	if type(info.itemLevel) == "number" then
		row.itemLevel = info.itemLevel
		row.requiredSkill = SkillRequired(info.itemLevel)
	elseif type(row.itemLevel) == "number" and type(row.requiredSkill) ~= "number" then
		row.requiredSkill = SkillRequired(row.itemLevel)
	end
	if type(info.classID) == "number" then
		row.classID = info.classID
	end
	if type(info.subclassID) == "number" then
		row.subclassID = info.subclassID
	end
	if info.inventoryType ~= nil then
		row.inventoryType = info.inventoryType
	end
	if type(info.bindType) == "number" then
		row.bindType = info.bindType
	end
	row.ready = ready == true
	row.failed = failed == true
	if failed == true then
		if type(failReason) == "string" and failReason ~= "" then
			row.failReason = failReason
		else
			row.failReason = "failed_item_data"
		end
	else
		row.failReason = nil
	end
end

local function ApplyItemData(row, loc)
	if type(row) ~= "table" then
		return
	end
	local itemId = row.itemId
	if type(itemId) ~= "number" then
		itemId = ItemIdFrom(row.link)
		Put(row, "itemId", itemId)
	end
	if type(itemId) ~= "number" then
		row.ready = false
		row.failed = true
		row.failReason = "failed_item_data"
		return
	end
	local itemLoc = ItemLocationFrom(row, loc)
	local cached = CachedById(itemId)
	local info = ReadItemInfo(itemId, row.link, itemLoc)
	local quality = info.quality
	if type(quality) ~= "number" then
		quality = row.quality
		info.quality = quality
	end
	local hasQuality = type(quality) == "number"
	if type(info.itemLevel) ~= "number" and type(row.itemLevel) == "number" then
		info.itemLevel = row.itemLevel
	end
	local hasItemLevel = type(info.itemLevel) == "number"
	if hasQuality and hasItemLevel then
		ApplyFields(row, info, true, false)
		return
	end
	if cached == true and not hasQuality then
		ApplyFields(row, info, false, true, "failed_cached_empty")
		return
	end
	row.ready = false
	row.failed = false
	row.failReason = nil
	if type(info.classID) == "number" then
		row.classID = info.classID
	end
	if type(info.subclassID) == "number" then
		row.subclassID = info.subclassID
	end
	if info.inventoryType ~= nil then
		row.inventoryType = info.inventoryType
	end
	if type(info.itemLevel) == "number" then
		row.itemLevel = info.itemLevel
		row.requiredSkill = SkillRequired(info.itemLevel)
	end
	if type(info.quality) == "number" then
		row.quality = info.quality
	end
	RequestLoad(itemId)
end

local function ScanCharacter()
	return { name = scanName, realm = scanRealm }
end

local function IdentityMatches()
	if type(scanName) ~= "string" then
		return false
	end
	return HuckIdentity.Same(ScanCharacter(), HuckIdentity.Live())
end

local function SnapshotMatches(character)
	if type(character) ~= "table" then
		return false
	end
	return HuckIdentity.Same(character, ScanCharacter())
end

local function WalkItems(items, visitor)
	if type(items) ~= "table" then
		return
	end
	local i = 1
	while i <= #items do
		local row = items[i]
		if type(row) == "table" then
			visitor(row)
		end
		i = i + 1
	end
end

local function EachCapturedRow(visitor)
	local db = HuckDB
	if type(db) == "table" then
		local latest = db.latest
		if type(latest) == "table" and SnapshotMatches(latest.character) then
			WalkItems(latest.equipment, visitor)
			if type(latest.bags) == "table" then
				WalkItems(latest.bags.items, visitor)
			end
			if type(latest.bank) == "table" then
				WalkItems(latest.bank.items, visitor)
			end
		end
		local bankCache = db.bankCache
		if type(bankCache) == "table" and HuckIdentity.Same(bankCache, ScanCharacter()) then
			WalkItems(bankCache.items, visitor)
		end
	end
	if type(sessionCacheProvider) ~= "function" then
		return
	end
	local cache = sessionCacheProvider()
	if type(cache) ~= "table" or not HuckIdentity.Same(cache, ScanCharacter()) then
		return
	end
	local sections = cache.sections
	if type(sections) ~= "table" then
		return
	end
	if type(sections.equipment) == "table" and type(sections.equipment.data) == "table" then
		WalkItems(sections.equipment.data, visitor)
	end
	if type(sections.bags) == "table" and type(sections.bags.data) == "table" then
		WalkItems(sections.bags.data.items, visitor)
	end
end

local function RefreshItemId(itemId, success)
	if type(itemId) ~= "number" or not IdentityMatches() then
		return
	end
	local function visit(row)
		if type(row) ~= "table" or row.itemId ~= itemId or row.ready == true then
			return
		end
		if success == true then
			ApplyItemData(row, nil)
		else
			row.failed = true
			row.ready = false
			row.failReason = "failed_load"
		end
	end
	local i = 1
	while i <= #liveRows do
		visit(liveRows[i])
		i = i + 1
	end
	EachCapturedRow(visit)
end

local function NoteIdentity(character)
	local name
	local realm
	if type(character) == "table" then
		name = character.name
		realm = character.realm
	end
	if type(name) ~= "string" then
		name = HuckIdentity.StoreValue(SafeCall(UnitName, PLAYER))
	end
	if type(realm) ~= "string" then
		realm = HuckIdentity.StoreValue(SafeCall(GetRealmName))
	end
	if type(scanName) == "string" then
		local incoming = { name = name, realm = realm }
		if type(character) == "table" then
			incoming.normalizedRealm = character.normalizedRealm
			incoming.unitRealm = character.unitRealm
		end
		if not HuckIdentity.Same(ScanCharacter(), incoming) then
			scanGeneration = scanGeneration + 1
			requestCount = 0
			pendingIds = {}
			liveRows = {}
		end
	end
	scanName = name
	scanRealm = realm
end

local function BeginScan(character)
	NoteIdentity(character)
	scanGeneration = scanGeneration + 1
	requestCount = 0
	pendingIds = {}
	liveRows = {}
end

local function Fill(row, loc)
	if type(row) ~= "table" then
		return row
	end
	ApplyItemData(row, loc)
	liveRows[#liveRows + 1] = row
	return row
end

local function OnReceived(itemId, success)
	local id = HuckIdentity.StoreValue(itemId)
	if type(id) ~= "number" then
		return
	end
	RefreshItemId(id, success == true)
end

local function OnEvent(_, event, itemId, success)
	if event == "GET_ITEM_INFO_RECEIVED" then
		OnReceived(itemId, success)
	end
end

frame = CreateFrame("Frame")
HuckIdentity.RegisterEvent(frame, "GET_ITEM_INFO_RECEIVED")
frame:SetScript("OnEvent", OnEvent)

HuckItemMetadata = {
	MAX_REQUESTS = MAX_REQUESTS,
	SkillRequired = SkillRequired,
	BeginScan = BeginScan,
	NoteIdentity = NoteIdentity,
	Fill = Fill,
	OnReceived = OnReceived,
	SetSessionCache = function(provider)
		sessionCacheProvider = provider
	end,
	RequestCount = function()
		return requestCount
	end,
	ScanGeneration = function()
		return scanGeneration
	end,
}
