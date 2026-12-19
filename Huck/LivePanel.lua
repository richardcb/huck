local Theme = HuckTheme
local Identity = HuckIdentity
local PLAYER = "player"
local SCALE_STEPS = { 0.8, 0.9, 1.0, 1.1, 1.2 }
local PANEL_W = 310
local PANEL_H = 304
local TITLE_H = 34
local ROW_H = 18
local SETTLE = 0.25
local CADENCE = 0.5
local TICK_SECONDS = 2
local LIVE_AGE = 5
local RECENT_CAP = 3
local CHAR_BAG_INDEX_NAMES = {
	"Backpack",
	"Bag_1",
	"Bag_2",
	"Bag_3",
	"Bag_4",
	"ReagentBag",
}
local EQUIP_SLOT_NAMES = {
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
local LIGHT_EVENTS = {
	"PLAYER_TARGET_CHANGED",
	"ZONE_CHANGED",
	"ZONE_CHANGED_INDOORS",
	"ZONE_CHANGED_NEW_AREA",
	"PLAYER_MONEY",
	"PLAYER_XP_UPDATE",
	"PLAYER_LEVEL_UP",
	"UPDATE_EXHAUSTION",
	"BANKFRAME_OPENED",
	"BANKFRAME_CLOSED",
	"PLAYER_REGEN_DISABLED",
	"PLAYER_REGEN_ENABLED",
}
local BUSY_EVENTS = {
	"BAG_UPDATE_DELAYED",
	"PLAYER_EQUIPMENT_CHANGED",
	"QUEST_LOG_UPDATE",
	"QUEST_ACCEPTED",
	"QUEST_TURNED_IN",
	"QUEST_REMOVED",
	"QUEST_WATCH_LIST_CHANGED",
}
local CLASS_LABEL = {
	elite = "Elite",
	rare = "Rare",
	rareelite = "Rare",
	worldboss = "Boss",
	boss = "Boss",
}

local LivePanel = {}
local window
local eventFrame
local shown = false
local eventsOn = false
local pendingCreate = false
local shotsHidden = false
local shownBeforeShots = false
local bankOpen = false
local heavyPending = false
local busyGen = 0
local lastHeavyAt
local bagBaseline
local gearBaseline
local recent = {}
local lastRefreshAt
local sessionQuestProgress = {}
local sessionFocusQuestId
local questCache
local questOkCache
local tickElapsed = 0

local function SafeCall(fn, ...)
	if type(fn) ~= "function" then
		return
	end
	local packed = { pcall(fn, ...) }
	if not packed[1] then
		return
	end
	return packed[2], packed[3], packed[4], packed[5]
end

local function After(seconds, fn)
	if C_Timer == nil or type(C_Timer.After) ~= "function" then
		fn()
		return
	end
	C_Timer.After(seconds, fn)
end

local function EnsureDB()
	if type(HuckDB) ~= "table" then
		HuckDB = {}
	end
	if type(HuckDB.ui) ~= "table" then
		HuckDB.ui = {}
	end
	return HuckDB.ui
end

local function HiddenPref()
	local ui = EnsureDB()
	return ui.livePanelHidden == true
end

local function InLockdown()
	if type(InCombatLockdown) ~= "function" then
		return false
	end
	local ok, value = pcall(InCombatLockdown)
	return ok and value == true
end

local function PlayerInCombat()
	if type(UnitAffectingCombat) == "function" then
		local value = HuckIdentity.StoreValue(SafeCall(UnitAffectingCombat, PLAYER))
		if value == true then
			return true
		end
	end
	return InLockdown()
end

local function StripMarkup(text)
	if type(text) ~= "string" then
		return text
	end
	local out = text
	out = string.gsub(out, "|c%x%x%x%x%x%x%x%x", "")
	out = string.gsub(out, "|r", "")
	out = string.gsub(out, "|H.-|h(.-)|h", "%1")
	out = string.gsub(out, "|T.-|t", "")
	out = string.gsub(out, "|A.-|a", "")
	out = string.gsub(out, "|K.-|k", "")
	out = string.gsub(out, "|n", " ")
	out = string.gsub(out, "|h", "")
	out = string.gsub(out, "[%c]", "")
	return out
end

local function CleanText(value)
	local stored = HuckIdentity.StoreValue(value)
	if type(stored) ~= "string" then
		return stored
	end
	local stripped = StripMarkup(stored)
	if stripped == "" then
		return nil
	end
	return stripped
end

local function Truncate(text, maxChars)
	if type(text) ~= "string" then
		return text
	end
	if #text <= maxChars then
		return text
	end
	return string.sub(text, 1, maxChars - 3) .. "..."
end

local function ItemIdFromLink(link)
	if type(link) ~= "string" then
		return nil
	end
	return tonumber(string.match(link, "item:(%d+)"))
end

local function ItemNameFromLink(link, itemId)
	if type(link) == "string" then
		local named = string.match(link, "|h%[(.-)%]|h")
		named = CleanText(named)
		if type(named) == "string" then
			return named
		end
	end
	if itemId ~= nil and C_Item ~= nil and type(C_Item.GetItemInfo) == "function" then
		local name = CleanText(HuckIdentity.StoreValue(SafeCall(C_Item.GetItemInfo, itemId)))
		if type(name) == "string" then
			return name
		end
	end
	if itemId ~= nil then
		return "Item #" .. tostring(itemId)
	end
	return "Item"
end

local function EnumField(enumTable, name)
	if type(enumTable) ~= "table" then
		return nil
	end
	local ok, value = pcall(function()
		return enumTable[name]
	end)
	if ok then
		return HuckIdentity.StoreValue(value)
	end
	return nil
end

local function NormalizeScale(raw)
	if type(raw) ~= "number" then
		return 1
	end
	local i = 1
	while i <= #SCALE_STEPS do
		if math.abs(raw - SCALE_STEPS[i]) < 0.001 then
			return SCALE_STEPS[i]
		end
		i = i + 1
	end
	return 1
end

local function SavedScale()
	return NormalizeScale(EnsureDB().livePanelScale)
end

local function VisibleTopLeft()
	if window == nil then
		return nil, nil
	end
	local left
	local top
	if window.GetLeft then
		left = window:GetLeft()
	end
	if window.GetTop then
		top = window:GetTop()
	end
	if type(left) == "number" and type(top) == "number" then
		return left, top
	end
	return nil, nil
end

local function SaveWindowPoint()
	if window == nil then
		return
	end
	local left, top = VisibleTopLeft()
	if left == nil then
		return
	end
	local ui = EnsureDB()
	ui.livePanelPoint = "TOPLEFT"
	ui.livePanelRelative = "BOTTOMLEFT"
	ui.livePanelX = left
	ui.livePanelY = top
end

local function RestoreWindowPoint()
	if window == nil then
		return
	end
	local ui = EnsureDB()
	local x = ui.livePanelX
	local y = ui.livePanelY
	local point = ui.livePanelPoint
	local relative = ui.livePanelRelative
	window:ClearAllPoints()
	if type(x) ~= "number" or type(y) ~= "number" then
		window:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -24, -80)
		return
	end
	if point == "TOPLEFT" or point == nil then
		window:SetPoint("TOPLEFT", UIParent, relative or "BOTTOMLEFT", x, y)
		return
	end
	if type(point) == "string" then
		window:SetPoint(point, UIParent, relative or point, x, y)
		return
	end
	window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
end

local function EffectiveScaleOf(frame)
	if frame ~= nil and frame.GetEffectiveScale then
		local scale = frame:GetEffectiveScale()
		if type(scale) == "number" and scale ~= 0 then
			return scale
		end
	end
	return 1
end

local function PinTopLeftAtScale(newScale)
	if window == nil then
		return
	end
	local oldEff = EffectiveScaleOf(window)
	local left
	local top
	if window.GetLeft then
		left = window:GetLeft()
	end
	if window.GetTop then
		top = window:GetTop()
	end
	if window.SetScale then
		window:SetScale(newScale)
	end
	local newEff = EffectiveScaleOf(window)
	if type(left) == "number" and type(top) == "number" and oldEff ~= 0 and newEff ~= 0 then
		window:ClearAllPoints()
		window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (left * oldEff) / newEff, (top * oldEff) / newEff)
	end
	SaveWindowPoint()
end

local function ApplySavedScale()
	if window == nil or window.SetScale == nil then
		return
	end
	window:SetScale(SavedScale())
end

local function SetText(fs, text)
	if Theme ~= nil and Theme.SetText ~= nil then
		Theme.SetText(fs, text or "")
		return
	end
	if fs ~= nil and fs.SetText then
		fs:SetText(text or "")
	end
end

local function FormatLiveAge(seconds)
	if type(seconds) ~= "number" or seconds < 0 then
		return nil
	end
	if seconds < LIVE_AGE then
		return "Live"
	end
	if seconds < 60 then
		return "Updated " .. tostring(math.floor(seconds + 0.5)) .. "s"
	end
	if seconds < 3600 then
		return "Updated " .. tostring(math.floor(seconds / 60 + 0.5)) .. "m"
	end
	local hours = math.floor(seconds / 3600 + 0.5)
	if hours < 48 then
		return "Updated " .. tostring(hours) .. "h"
	end
	return "Updated " .. tostring(math.floor(hours / 24 + 0.5)) .. "d"
end

local function FormatBankAge(seconds)
	if type(seconds) ~= "number" or seconds < 0 then
		return "Bank cached (age unknown)"
	end
	if seconds < 60 then
		return "Bank cached " .. tostring(math.max(0, math.floor(seconds + 0.5))) .. "s"
	end
	if seconds < 3600 then
		return "Bank cached " .. tostring(math.floor(seconds / 60 + 0.5)) .. "m"
	end
	local hours = math.floor(seconds / 3600 + 0.5)
	if hours < 48 then
		return "Bank cached " .. tostring(hours) .. "h"
	end
	return "Bank cached " .. tostring(math.floor(hours / 24 + 0.5)) .. "d"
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

local function CollectLight()
	local level = HuckIdentity.StoreValue(SafeCall(UnitLevel, PLAYER))
	local xp = HuckIdentity.StoreValue(SafeCall(UnitXP, PLAYER))
	local xpMax = HuckIdentity.StoreValue(SafeCall(UnitXPMax, PLAYER))
	local rested = HuckIdentity.StoreValue(SafeCall(GetXPExhaustion))
	local money = HuckIdentity.StoreValue(SafeCall(GetMoney))
	local zone = CleanText(HuckIdentity.StoreValue(SafeCall(GetRealZoneText)))
	local subzone = CleanText(HuckIdentity.StoreValue(SafeCall(GetSubZoneText)))
	local inInstance = HuckIdentity.StoreValue(SafeCall(IsInInstance))
	local mapID
	if C_Map ~= nil and C_Map.GetBestMapForUnit then
		mapID = HuckIdentity.StoreValue(SafeCall(C_Map.GetBestMapForUnit, PLAYER))
	end
	local x
	local y
	if mapID ~= nil and C_Map ~= nil and C_Map.GetPlayerMapPosition then
		local position = SafeCall(C_Map.GetPlayerMapPosition, mapID, PLAYER)
		x, y = ReadXY(position)
	end
	return {
		level = level,
		xp = xp,
		xpMax = xpMax,
		rested = rested,
		money = money,
		zone = zone,
		subzone = subzone,
		inInstance = inInstance == true,
		x = x,
		y = y,
	}
end

local function CollectTarget()
	if type(UnitExists) ~= "function" then
		return { kind = "none" }
	end
	local rawExists = SafeCall(UnitExists, "target")
	if HuckIdentity.IsSecret(rawExists) or (rawExists ~= nil and not HuckIdentity.CanAccess(rawExists)) then
		if PlayerInCombat() then
			return { kind = "hidden" }
		end
		return { kind = "unavailable" }
	end
	local exists = HuckIdentity.StoreValue(rawExists)
	if exists ~= true then
		return { kind = "none" }
	end
	local isSelf = HuckIdentity.StoreValue(SafeCall(UnitIsUnit, "target", PLAYER))
	if isSelf == true then
		return { kind = "self" }
	end
	local name = CleanText(HuckIdentity.StoreValue(SafeCall(UnitName, "target")))
	local level = HuckIdentity.StoreValue(SafeCall(UnitLevel, "target"))
	local classification = HuckIdentity.StoreValue(SafeCall(UnitClassification, "target"))
	local isPlayer = HuckIdentity.StoreValue(SafeCall(UnitIsPlayer, "target"))
	if name == nil then
		if PlayerInCombat() then
			return { kind = "hidden" }
		end
		return { kind = "unavailable" }
	end
	if isPlayer == true then
		return { kind = "player", level = level }
	end
	return {
		kind = "npc",
		name = name,
		level = level,
		classification = classification,
	}
end

local function QuestObjectiveSummary(quest)
	if quest.failed == true then
		return "Failed"
	end
	if quest.complete == true then
		return "Ready"
	end
	local objectives = quest.objectives
	if type(objectives) ~= "table" or #objectives == 0 then
		return nil
	end
	local have = 0
	local need = 0
	local i = 1
	while i <= #objectives do
		local obj = objectives[i]
		if type(obj) == "table" then
			if type(obj.have) == "number" then
				have = have + obj.have
			end
			if type(obj.need) == "number" then
				need = need + obj.need
			end
		end
		i = i + 1
	end
	if need > 0 then
		return tostring(have) .. "/" .. tostring(need)
	end
	return nil
end

local function CollectQuests()
	if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then
		return nil, false
	end
	local numShown = HuckIdentity.StoreValue(SafeCall(C_QuestLog.GetNumQuestLogEntries))
	if type(numShown) ~= "number" or numShown < 0 then
		return nil, false
	end
	local quests = {}
	local index = 1
	while index <= numShown do
		local info = SafeCall(C_QuestLog.GetInfo, index)
		if type(info) == "table" and HuckIdentity.CanAccessTable(info) and info.isHeader ~= true then
			local questID = HuckIdentity.StoreValue(info.questID)
			local quest = {
				questId = questID,
				title = CleanText(HuckIdentity.StoreValue(info.title)),
				complete = false,
				failed = false,
				objectives = {},
				progressKey = "",
			}
			if questID and C_QuestLog.IsComplete then
				quest.complete = HuckIdentity.StoreValue(SafeCall(C_QuestLog.IsComplete, questID)) == true
			end
			if questID and C_QuestLog.IsFailed then
				quest.failed = HuckIdentity.StoreValue(SafeCall(C_QuestLog.IsFailed, questID)) == true
			end
			if questID and C_QuestLog.GetQuestObjectives then
				local objectives = SafeCall(C_QuestLog.GetQuestObjectives, questID)
				if type(objectives) == "table" and HuckIdentity.CanAccessTable(objectives) then
					local n = 1
					while n <= #objectives do
						local obj = objectives[n]
						if type(obj) == "table" and HuckIdentity.CanAccessTable(obj) then
							quest.objectives[#quest.objectives + 1] = {
								have = HuckIdentity.StoreValue(obj.numFulfilled),
								need = HuckIdentity.StoreValue(obj.numRequired),
								finished = HuckIdentity.StoreValue(obj.finished),
							}
						end
						n = n + 1
					end
				end
			end
			quest.summary = QuestObjectiveSummary(quest)
			quest.progressKey = tostring(quest.summary or "") .. tostring(quest.complete) .. tostring(quest.failed)
			quests[#quests + 1] = quest
		end
		index = index + 1
	end
	return quests, true
end

local function ValidQuestId(id)
	return type(id) == "number" and id > 0
end

local function QuestIsOpen(quest)
	return quest ~= nil and quest.complete ~= true and quest.failed ~= true
end

local function WatchedQuestId()
	if C_SuperTrack ~= nil and type(C_SuperTrack.GetSuperTrackedQuestID) == "function" then
		local id = HuckIdentity.StoreValue(SafeCall(C_SuperTrack.GetSuperTrackedQuestID))
		if ValidQuestId(id) then
			return id
		end
	end
	if C_QuestLog ~= nil and type(C_QuestLog.GetNumQuestWatches) == "function" and type(C_QuestLog.GetQuestIDForQuestWatchIndex) == "function" then
		local n = HuckIdentity.StoreValue(SafeCall(C_QuestLog.GetNumQuestWatches))
		if type(n) == "number" and n >= 1 then
			local id = HuckIdentity.StoreValue(SafeCall(C_QuestLog.GetQuestIDForQuestWatchIndex, 1))
			if ValidQuestId(id) then
				return id
			end
		end
	end
	return nil
end

local function FindQuest(quests, questId)
	if type(quests) ~= "table" or questId == nil then
		return nil
	end
	local i = 1
	while i <= #quests do
		if quests[i].questId == questId then
			return quests[i]
		end
		i = i + 1
	end
	return nil
end

local function QuestProgressed(quest)
	if quest == nil or not ValidQuestId(quest.questId) then
		return false
	end
	local prev = sessionQuestProgress[quest.questId]
	return prev ~= nil and prev ~= quest.progressKey
end

local function FirstProgressedQuest(quests)
	local i = 1
	while i <= #quests do
		if QuestProgressed(quests[i]) then
			return quests[i]
		end
		i = i + 1
	end
	return nil
end

local function RememberProgressedFocus(quest)
	if QuestIsOpen(quest) then
		sessionFocusQuestId = quest.questId
		return
	end
	if quest ~= nil then
		sessionFocusQuestId = nil
	end
end

local function PickQuest(quests)
	if type(quests) ~= "table" then
		return nil, 0
	end
	local active = #quests
	local progressed = FirstProgressedQuest(quests)
	local watched = FindQuest(quests, WatchedQuestId())
	if QuestIsOpen(watched) and QuestProgressed(watched) then
		RememberProgressedFocus(watched)
	else
		RememberProgressedFocus(progressed)
	end
	if watched ~= nil then
		return watched, active
	end
	if progressed ~= nil then
		return progressed, active
	end
	local focused = FindQuest(quests, sessionFocusQuestId)
	if QuestIsOpen(focused) then
		return focused, active
	end
	local i = 1
	while i <= #quests do
		if QuestIsOpen(quests[i]) then
			return quests[i], active
		end
		i = i + 1
	end
	if active > 0 then
		return quests[1], active
	end
	return nil, 0
end

local function RememberQuestProgress(quests)
	if type(quests) ~= "table" then
		return
	end
	local i = 1
	while i <= #quests do
		local quest = quests[i]
		if quest.questId ~= nil then
			sessionQuestProgress[quest.questId] = quest.progressKey
		end
		i = i + 1
	end
end

local function CollectBagsLight()
	local counts = {}
	local free = 0
	local total = 0
	local anyRead = false
	local usedEnum = false
	local function ReadBag(bag)
		if C_Container == nil or type(C_Container.GetContainerNumSlots) ~= "function" then
			return
		end
		local slots = HuckIdentity.StoreValue(SafeCall(C_Container.GetContainerNumSlots, bag))
		if type(slots) ~= "number" or slots < 0 then
			return
		end
		anyRead = true
		if slots == 0 then
			return
		end
		total = total + slots
		local slot = 1
		while slot <= slots do
			local info
			if type(C_Container.GetContainerItemInfo) == "function" then
				info = SafeCall(C_Container.GetContainerItemInfo, bag, slot)
			end
			local itemId
			local count = 1
			local link
			if type(info) == "table" and HuckIdentity.CanAccessTable(info) then
				itemId = HuckIdentity.StoreValue(info.itemID)
				count = HuckIdentity.StoreValue(info.stackCount) or 1
				link = HuckIdentity.StoreValue(info.hyperlink)
			end
			if itemId == nil then
				free = free + 1
			else
				local row = counts[itemId]
				if row == nil then
					row = { count = 0, link = link }
					counts[itemId] = row
				end
				row.count = row.count + count
				if row.link == nil then
					row.link = link
				end
			end
			slot = slot + 1
		end
	end
	local i = 1
	while i <= #CHAR_BAG_INDEX_NAMES do
		local bagIndex = EnumField(Enum and Enum.BagIndex, CHAR_BAG_INDEX_NAMES[i])
		if bagIndex ~= nil then
			usedEnum = true
			ReadBag(bagIndex)
		end
		i = i + 1
	end
	if not usedEnum then
		local bag = 0
		while bag <= 4 do
			ReadBag(bag)
			bag = bag + 1
		end
	end
	return counts, free, total, anyRead
end

local function CollectGearLight()
	local equipped = {}
	if type(GetInventoryItemLink) ~= "function" then
		return equipped
	end
	local i = 1
	while i <= #EQUIP_SLOT_NAMES do
		local slot = HuckIdentity.StoreValue(SafeCall(GetInventorySlotInfo, EQUIP_SLOT_NAMES[i]))
		if type(slot) == "number" then
			local link = HuckIdentity.StoreValue(SafeCall(GetInventoryItemLink, PLAYER, slot))
			if type(link) == "string" then
				equipped[slot] = { itemId = ItemIdFromLink(link), link = link }
			end
		end
		i = i + 1
	end
	return equipped
end

local function PushRecent(text)
	if type(text) ~= "string" or text == "" then
		return
	end
	recent[#recent + 1] = text
	while #recent > RECENT_CAP do
		table.remove(recent, 1)
	end
end

local function DiffBags(prev, nextCounts)
	if type(prev) ~= "table" or type(nextCounts) ~= "table" then
		return
	end
	local seen = {}
	for itemId, row in pairs(nextCounts) do
		seen[itemId] = true
		local before = prev[itemId]
		local oldCount = 0
		if type(before) == "table" and type(before.count) == "number" then
			oldCount = before.count
		end
		local newCount = row.count or 0
		local delta = newCount - oldCount
		if delta ~= 0 then
			local name = ItemNameFromLink(row.link, itemId)
			if delta > 0 then
				PushRecent("+" .. tostring(delta) .. " " .. name)
			else
				PushRecent("-" .. tostring(-delta) .. " " .. name)
			end
		end
	end
	for itemId, row in pairs(prev) do
		if seen[itemId] ~= true then
			local name = ItemNameFromLink(row.link, itemId)
			PushRecent("-" .. tostring(row.count or 1) .. " " .. name)
		end
	end
end

local function DiffGear(prev, nextGear)
	if type(prev) ~= "table" or type(nextGear) ~= "table" then
		return
	end
	local seen = {}
	for slot, row in pairs(nextGear) do
		seen[slot] = true
		local before = prev[slot]
		if before == nil then
			PushRecent("Equipped " .. ItemNameFromLink(row.link, row.itemId))
		elseif before.itemId ~= row.itemId then
			PushRecent("Unequipped " .. ItemNameFromLink(before.link, before.itemId))
			PushRecent("Equipped " .. ItemNameFromLink(row.link, row.itemId))
		end
	end
	for slot, row in pairs(prev) do
		if seen[slot] ~= true then
			PushRecent("Unequipped " .. ItemNameFromLink(row.link, row.itemId))
		end
	end
end

local function XpLines(light)
	if type(light.level) ~= "number" then
		return "Unavailable", nil, nil
	end
	if light.level >= 60 then
		return "Lv 60  Max level", nil, nil
	end
	local head = "Lv " .. tostring(light.level)
	local detail
	if type(light.xp) == "number" and type(light.xpMax) == "number" and light.xpMax > 0 then
		local pct = math.floor((light.xp / light.xpMax) * 100 + 0.5)
		detail = tostring(light.xp) .. " / " .. tostring(light.xpMax) .. " (" .. tostring(pct) .. "%)"
	else
		detail = "Unavailable"
	end
	local rested
	if type(light.rested) == "number" and light.rested > 0 then
		rested = "Rested " .. tostring(light.rested)
	end
	return head, detail, rested
end

local function ZoneText(light)
	if type(light.zone) ~= "string" then
		return "Unavailable"
	end
	local text = light.zone
	if type(light.subzone) == "string" and light.subzone ~= "" and light.subzone ~= light.zone then
		text = text .. " / " .. light.subzone
	end
	if light.inInstance then
		text = text .. " (instance)"
	end
	return text
end

local function CoordsText(light)
	if type(light.x) ~= "number" or type(light.y) ~= "number" then
		return "Unavailable"
	end
	return string.format("%.1f, %.1f", light.x * 100, light.y * 100)
end

local function TargetText(target)
	if target == nil or target.kind == "none" then
		return "None"
	end
	if target.kind == "self" then
		return "Self"
	end
	if target.kind == "hidden" then
		return "Hidden (combat)"
	end
	if target.kind == "unavailable" then
		return "Unavailable"
	end
	if target.kind == "player" then
		if type(target.level) == "number" then
			return "Player  Lv " .. tostring(target.level)
		end
		return "Player"
	end
	local name = Truncate(target.name or "Unavailable", 22)
	local level = target.level
	local levelText = "??"
	if type(level) == "number" then
		if level < 0 then
			levelText = "??"
		else
			levelText = tostring(level)
		end
	end
	local text = name .. "  Lv " .. levelText
	local classLabel = CLASS_LABEL[target.classification]
	if type(classLabel) == "string" then
		text = text .. "  " .. classLabel
	end
	return text
end

local function BankText()
	if bankOpen then
		return "Bank open"
	end
	if type(HuckDB) ~= "table" or type(HuckDB.bankCache) ~= "table" then
		return "Bank not yet scanned"
	end
	local cache = HuckDB.bankCache
	local live = nil
	if Identity ~= nil and Identity.Live ~= nil then
		live = Identity.Live()
	end
	if Identity == nil or Identity.Same(cache, live) ~= true then
		return "Bank not yet scanned"
	end
	local stamp = cache.cachedServerTime
	if type(stamp) ~= "number" then
		return "Bank cached (age unknown)"
	end
	local now = HuckIdentity.StoreValue(SafeCall(GetServerTime))
	if type(now) ~= "number" then
		return "Bank cached (age unknown)"
	end
	return FormatBankAge(now - stamp)
end

local function StatusKindAndText()
	if PlayerInCombat() then
		if heavyPending then
			return "stale", "Combat deferred"
		end
		return "cached", "Combat"
	end
	if type(lastRefreshAt) ~= "number" then
		return "cached", "Cached"
	end
	local now = HuckIdentity.StoreValue(SafeCall(GetTime))
	if type(now) ~= "number" then
		return "live", "Live"
	end
	local label = FormatLiveAge(now - lastRefreshAt)
	if label == "Live" then
		return "live", "Live"
	end
	return "cached", label or "Cached"
end

local function Paint(opts)
	if window == nil then
		return
	end
	local isTick = type(opts) == "table" and opts.tick == true
	local light = CollectLight()
	local zoneText = ZoneText(light)
	local coordsText = CoordsText(light)
	local targetText = TargetText(CollectTarget())
	local prevZone = window.rows.zone.value:GetText()
	local prevCoords = window.rows.coords.value:GetText()
	local prevTarget = window.rows.target.value:GetText()
	local xp, xpDetail, xpRested = XpLines(light)
	local prevXp = window.rows.xp.value:GetText()
	local prevXpDetail = window.rows.xp.detail:GetText()
	SetText(window.rows.xp.value, xp)
	SetText(window.rows.xp.detail, xpDetail or "")
	SetText(window.rows.xp.rested, xpRested or "")
	if window.rows.xp.bar ~= nil then
		if type(light.xp) == "number" and type(light.xpMax) == "number" and light.xpMax > 0 then
			window.rows.xp.bar:SetValues(light.xp, light.xpMax, type(light.rested) == "number" and light.rested or 0)
		else
			window.rows.xp.bar:SetValues(0, 1, 0)
		end
	end
	if window.rows.gold.money ~= nil and Theme ~= nil and Theme.PaintMoney then
		if light.money == nil then
			Theme.PaintMoney(window.rows.gold.money, nil, { missing = "Unavailable" })
		else
			Theme.PaintMoney(window.rows.gold.money, light.money, { withCopper = true })
		end
	end
	SetText(window.rows.zone.value, zoneText)
	if window.rows.zone.hit ~= nil and Theme.Hover then
		Theme.Hover(window.rows.zone.hit, "Zone", { zoneText })
	end
	SetText(window.rows.coords.value, coordsText)
	SetText(window.rows.target.value, targetText)
	local quests = questCache
	local questOk = questOkCache
	if questOk ~= true then
		SetText(window.rows.quest.value, "Unavailable")
		SetText(window.rows.quest.detail, "")
		SetText(window.rows.quest.count, "")
	else
		local picked, active = PickQuest(quests)
		RememberQuestProgress(quests)
		if active == 0 or picked == nil then
			SetText(window.rows.quest.value, "None")
			SetText(window.rows.quest.detail, "")
			SetText(window.rows.quest.count, "0 active")
		else
			SetText(window.rows.quest.value, Truncate(picked.title or "Unavailable", 28))
			SetText(window.rows.quest.detail, picked.summary or "")
			SetText(window.rows.quest.count, tostring(active) .. " active")
		end
	end
	local free
	local total
	if window.bagFree ~= nil then
		free = window.bagFree
		total = window.bagTotal
	end
	if type(free) == "number" and type(total) == "number" then
		SetText(window.rows.bags.value, tostring(free) .. "/" .. tostring(total) .. " free")
	else
		SetText(window.rows.bags.value, "Unavailable")
	end
	local recentText = #recent == 0 and "No changes yet" or table.concat(recent, " / ")
	SetText(window.rows.recent.value, recentText)
	if window.rows.recent.hit ~= nil and Theme.Hover then
		Theme.Hover(window.rows.recent.hit, "Recent changes", { recentText })
	end
	SetText(window.rows.bank.value, BankText())
	local changed = zoneText ~= prevZone
		or coordsText ~= prevCoords
		or targetText ~= prevTarget
		or xp ~= prevXp
		or (xpDetail or "") ~= (prevXpDetail or "")
	if not isTick or changed or lastRefreshAt == nil then
		lastRefreshAt = HuckIdentity.StoreValue(SafeCall(GetTime)) or lastRefreshAt
	end
	local kind, status = StatusKindAndText()
	if Theme ~= nil and Theme.PaintStatusChip then
		Theme.PaintStatusChip(window.statusChip, kind, status)
	end
end

local function ScanHeavy()
	heavyPending = false
	local counts, free, total, bagOk = CollectBagsLight()
	local gear = CollectGearLight()
	if bagOk then
		if bagBaseline ~= nil then
			DiffBags(bagBaseline, counts)
		end
		bagBaseline = counts
	end
	if gearBaseline ~= nil then
		DiffGear(gearBaseline, gear)
	end
	gearBaseline = gear
	if window ~= nil then
		if bagOk then
			window.bagFree = free
			window.bagTotal = total
		else
			window.bagFree = nil
			window.bagTotal = nil
		end
	end
	local quests, questOk = CollectQuests()
	questCache = quests
	questOkCache = questOk
	lastHeavyAt = HuckIdentity.StoreValue(SafeCall(GetTime))
	Paint()
end

local function RequestHeavy()
	if PlayerInCombat() then
		heavyPending = true
		Paint()
		return
	end
	ScanHeavy()
end

local function ArmBusy()
	if shown ~= true then
		return
	end
	busyGen = busyGen + 1
	local gen = busyGen
	local delay = SETTLE
	local now = HuckIdentity.StoreValue(SafeCall(GetTime))
	if type(now) == "number" and type(lastHeavyAt) == "number" then
		local wait = CADENCE - (now - lastHeavyAt)
		if wait > delay then
			delay = wait
		end
	end
	After(delay, function()
		if gen ~= busyGen or shown ~= true then
			return
		end
		RequestHeavy()
	end)
end

local function RegisterNamed(frame, event)
	if Identity == nil or Identity.RegisterEvent == nil then
		return false
	end
	return Identity.RegisterEvent(frame, event) == true
end

local function UnregisterNamed(frame, event)
	if frame == nil or type(event) ~= "string" then
		return
	end
	if type(frame.UnregisterEvent) == "function" then
		pcall(frame.UnregisterEvent, frame, event)
	end
	if frame.events ~= nil then
		frame.events[event] = nil
	end
end

local function UnregisterAllLive(frame)
	if frame == nil then
		return
	end
	local i = 1
	while i <= #LIGHT_EVENTS do
		UnregisterNamed(frame, LIGHT_EVENTS[i])
		i = i + 1
	end
	i = 1
	while i <= #BUSY_EVENTS do
		UnregisterNamed(frame, BUSY_EVENTS[i])
		i = i + 1
	end
	UnregisterNamed(frame, "BAG_UPDATE")
end

local function OnLiveEvent(_, event)
	if event == "PLAYER_REGEN_ENABLED" then
		if pendingCreate then
			pendingCreate = false
			LivePanel.Show()
		elseif shown == true then
			if heavyPending then
				RequestHeavy()
			else
				Paint()
			end
		end
		return
	end
	if event == "PLAYER_REGEN_DISABLED" then
		if shown == true then
			Paint()
		end
		return
	end
	if shown ~= true then
		return
	end
	if event == "BANKFRAME_OPENED" then
		bankOpen = true
		Paint()
		return
	end
	if event == "BANKFRAME_CLOSED" then
		bankOpen = false
		Paint()
		return
	end
	if event == "BAG_UPDATE" or event == "BAG_UPDATE_DELAYED" or event == "PLAYER_EQUIPMENT_CHANGED" then
		ArmBusy()
		return
	end
	if event == "QUEST_LOG_UPDATE" or event == "QUEST_ACCEPTED" or event == "QUEST_TURNED_IN" then
		ArmBusy()
		return
	end
	if event == "QUEST_REMOVED" or event == "QUEST_WATCH_LIST_CHANGED" then
		ArmBusy()
		return
	end
	Paint()
end

local function RegisterLiveEvents()
	if eventFrame == nil or eventsOn == true then
		return
	end
	local i = 1
	while i <= #LIGHT_EVENTS do
		RegisterNamed(eventFrame, LIGHT_EVENTS[i])
		i = i + 1
	end
	local delayed = RegisterNamed(eventFrame, "BAG_UPDATE_DELAYED")
	if delayed ~= true then
		RegisterNamed(eventFrame, "BAG_UPDATE")
	end
	i = 1
	while i <= #BUSY_EVENTS do
		local name = BUSY_EVENTS[i]
		if name ~= "BAG_UPDATE_DELAYED" then
			RegisterNamed(eventFrame, name)
		end
		i = i + 1
	end
	eventFrame:SetScript("OnEvent", OnLiveEvent)
	eventsOn = true
end

local function EnsureEventFrame()
	if eventFrame ~= nil or type(CreateFrame) ~= "function" then
		return
	end
	eventFrame = CreateFrame("Frame", "HuckLivePanelEvents")
	eventFrame:SetScript("OnEvent", OnLiveEvent)
end

local function AddRow(parent, key, label, y, withHit)
	local row = {}
	row.label = Theme.Label(parent, "body", 11, Theme.MUTED)
	row.label:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, y)
	row.label:SetWidth(56)
	SetText(row.label, label)
	row.value = Theme.Text(parent, "body", 11, Theme.TEXT, 224)
	row.value:SetPoint("TOPLEFT", parent, "TOPLEFT", 72, y)
	if withHit then
		local hit = CreateFrame("Frame", nil, parent)
		hit:SetPoint("TOPLEFT", parent, "TOPLEFT", 72, y)
		hit:SetSize(224, ROW_H - 2)
		if hit.EnableMouse then
			hit:EnableMouse(true)
		end
		row.hit = hit
	end
	row.y = y
	parent.rows[key] = row
	return row
end

local function PaintLiveTheme(frame)
	if frame == nil then
		return
	end
	Theme.SetFill(frame.bgFill, Theme.WINDOW, 0.95)
	Theme.PaintBorder(frame.outerEdges, Theme.BORDER_FRAME)
	Theme.SyncBackdrop(frame, "live")
	Theme.SetVerticalGradient(frame.titleFill, Theme.CHROME_HEADER, Theme.CHROME_HEADER_BOT)
	Theme.SetFill(frame.titleRule, Theme.BORDER)
	Theme.SetColor(frame.titleName, Theme.ACCENT)
end

local function BuildWindow()
	if window ~= nil or type(CreateFrame) ~= "function" then
		return
	end
	if Theme == nil then
		return
	end
	local frame = CreateFrame("Frame", "HuckLivePanelFrame", UIParent)
	frame:SetSize(PANEL_W, PANEL_H)
	frame:SetFrameStrata("MEDIUM")
	if frame.SetClampedToScreen then
		frame:SetClampedToScreen(true)
	end
	if frame.EnableMouse then
		frame:EnableMouse(true)
	end
	if frame.SetMovable then
		frame:SetMovable(true)
	end
	if frame.RegisterForDrag then
		frame:RegisterForDrag("LeftButton")
	end
	frame.bgFill = Theme.Fill(frame, Theme.WINDOW, 0.95)
	frame.outerEdges = Theme.Border(frame, Theme.BORDER_FRAME, 2)
	frame.rows = {}

	local title = CreateFrame("Frame", nil, frame)
	title:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, -2)
	title:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -2, -2)
	title:SetHeight(TITLE_H - 2)
	if title.EnableMouse then
		title:EnableMouse(true)
	end
	if title.RegisterForDrag then
		title:RegisterForDrag("LeftButton")
	end
	frame.titleFill = Theme.Fill(title, Theme.CHROME_HEADER, 1)
	frame.titleRule = Theme.Hairline(title, Theme.BORDER)
	frame.titleRule:SetPoint("BOTTOMLEFT", title, "BOTTOMLEFT", 0, 0)
	frame.titleRule:SetPoint("BOTTOMRIGHT", title, "BOTTOMRIGHT", 0, 0)
	frame.titleRule:SetHeight(1)

	local badge = Theme.CoinBadge(title, 18)
	badge:SetPoint("LEFT", title, "LEFT", 8, 0)
	local name = Theme.Label(title, "title", 12, Theme.ACCENT)
	name:SetPoint("LEFT", badge, "RIGHT", 6, 0)
	SetText(name, "Huck Live")
	frame.titleName = name

	local close = Theme.Button(title, "x", {
		variant = "danger",
		width = 20,
		height = 20,
		fontSize = 11,
		style = "title",
		tooltipTitle = "Hide live panel",
		tooltipLines = {
			"Hide live panel. Type /huck panel or use your keybinding to reopen.",
		},
		onClick = function()
			LivePanel.Hide({ persist = true })
		end,
	})
	close:SetPoint("RIGHT", title, "RIGHT", -6, 0)
	frame.closeBtn = close

	local settingsBtn = Theme.Button(title, "*", {
		variant = "secondary",
		width = 20,
		height = 20,
		fontSize = 11,
		style = "title",
		tooltipTitle = "Live HUD settings",
		tooltipLines = {
			"Open Huck Display & Live HUD settings.",
		},
		onClick = function()
			if HuckDashboard ~= nil and type(HuckDashboard.Show) == "function" then
				HuckDashboard.Show()
			end
			if HuckSettingsDrawer ~= nil and type(HuckSettingsDrawer.Show) == "function" then
				HuckSettingsDrawer.Show()
			end
		end,
	})
	settingsBtn:SetPoint("RIGHT", close, "LEFT", -4, 0)
	frame.settingsBtn = settingsBtn

	local chip = Theme.StatusPill(title, "Live")
	chip:SetPoint("RIGHT", settingsBtn, "LEFT", -6, 0)
	frame.statusChip = chip
	if Theme.Hover then
		Theme.Hover(chip, "Live status", {
			"Age is time since this panel last refreshed from live APIs.",
			"Combat defers bag, gear, and quest rescans until combat ends.",
			"Bank stays cached until you open it.",
		})
	end

	local function BeginMove()
		if frame.StartMoving then
			frame:StartMoving()
		end
	end
	local function EndMove()
		if frame.StopMovingOrSizing then
			frame:StopMovingOrSizing()
		end
		SaveWindowPoint()
	end
	title:SetScript("OnDragStart", BeginMove)
	title:SetScript("OnDragStop", EndMove)
	frame:SetScript("OnDragStart", BeginMove)
	frame:SetScript("OnDragStop", EndMove)

	local y = -(TITLE_H + 8)
	local xp = AddRow(frame, "xp", "XP", y)
	xp.bar = Theme.ProgressBar(frame, 224, 6, {
		primaryColor = Theme.XP_FILL,
		secondaryColor = Theme.RESTED_FILL,
	})
	xp.bar:SetPoint("TOPLEFT", frame, "TOPLEFT", 72, y - 16)
	xp.detail = Theme.Text(frame, "body", 11, Theme.TEXT, 224)
	xp.detail:SetPoint("TOPLEFT", frame, "TOPLEFT", 72, y - 26)
	xp.rested = Theme.Text(frame, "body", 11, Theme.INFO, 224)
	xp.rested:SetPoint("TOPLEFT", frame, "TOPLEFT", 72, y - 42)
	y = y - 62
	local gold = AddRow(frame, "gold", "Gold", y)
	gold.money = Theme.Money(frame, { size = 10, fontSize = 11, withCopper = true })
	if Theme.PlaceMoney then
		Theme.PlaceMoney(gold.money, gold.value, "TOPLEFT", 0, -6)
	end
	SetText(gold.value, "")
	y = y - ROW_H - 2
	AddRow(frame, "zone", "Zone", y, true)
	y = y - ROW_H - 2
	AddRow(frame, "coords", "Coords", y)
	y = y - ROW_H - 2
	AddRow(frame, "target", "Target", y)
	y = y - ROW_H - 2
	local quest = AddRow(frame, "quest", "Quest", y)
	quest.detail = Theme.Text(frame, "body", 11, Theme.TEXT, 224)
	quest.detail:SetPoint("TOPLEFT", frame, "TOPLEFT", 72, y - 16)
	quest.count = Theme.Text(frame, "body", 11, Theme.MUTED, 224)
	quest.count:SetPoint("TOPLEFT", frame, "TOPLEFT", 72, y - 32)
	y = y - 50
	AddRow(frame, "bags", "Bags", y)
	y = y - ROW_H - 2
	AddRow(frame, "recent", "Recent", y, true)
	y = y - ROW_H - 2
	AddRow(frame, "bank", "Bank", y)

	tickElapsed = 0
	frame:SetScript("OnUpdate", function(_, elapsed)
		if shown ~= true then
			return
		end
		local step = elapsed
		if type(step) ~= "number" then
			step = 0
		end
		tickElapsed = tickElapsed + step
		if tickElapsed < TICK_SECONDS then
			return
		end
		tickElapsed = 0
		Paint({ tick = true })
	end)

	window = frame
	PaintLiveTheme(window)
	Theme.OnThemeChanged(function()
		PaintLiveTheme(window)
	end)
	ApplySavedScale()
	RestoreWindowPoint()
end

local function StopLive()
	busyGen = busyGen + 1
	shown = false
	if eventFrame ~= nil then
		UnregisterAllLive(eventFrame)
	end
	eventsOn = false
	if window ~= nil and window.Hide then
		window:Hide()
	end
end

function LivePanel.Window()
	return window
end

function LivePanel.IsShown()
	return shown == true and window ~= nil and window:IsShown() == true
end

function LivePanel.Show()
	if shotsHidden then
		return
	end
	EnsureDB().livePanelHidden = false
	EnsureEventFrame()
	if InLockdown() then
		pendingCreate = true
		if eventFrame ~= nil then
			RegisterNamed(eventFrame, "PLAYER_REGEN_ENABLED")
		end
		return
	end
	pendingCreate = false
	BuildWindow()
	if window == nil then
		return
	end
	RegisterLiveEvents()
	shown = true
	ApplySavedScale()
	RestoreWindowPoint()
	if window.Show then
		window:Show()
	end
	RequestHeavy()
	Paint()
end

function LivePanel.Hide(opts)
	opts = opts or {}
	if opts.persist == true then
		EnsureDB().livePanelHidden = true
	end
	pendingCreate = false
	StopLive()
end

function LivePanel.Toggle()
	if LivePanel.IsShown() then
		LivePanel.Hide({ persist = true })
		return
	end
	LivePanel.Show()
end

function LivePanel.Reset()
	local ui = EnsureDB()
	ui.livePanelHidden = false
	ui.livePanelPoint = nil
	ui.livePanelRelative = nil
	ui.livePanelX = nil
	ui.livePanelY = nil
	ui.livePanelScale = 1
	if window ~= nil and window.SetScale then
		window:SetScale(1)
	end
	if window ~= nil then
		window:ClearAllPoints()
		window:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -24, -80)
	end
	LivePanel.Show()
end

function LivePanel.SetScale(raw)
	local scale = NormalizeScale(raw)
	EnsureDB().livePanelScale = scale
	if window == nil then
		return
	end
	local current = 1
	if window.GetScale then
		local existing = window:GetScale()
		if type(existing) == "number" and existing ~= 0 then
			current = existing
		end
	end
	if math.abs(current - scale) < 0.001 then
		return
	end
	PinTopLeftAtScale(scale)
end

function LivePanel.OnEntering(_isInitialLogin, _isReloadingUi)
	if HiddenPref() then
		return
	end
	LivePanel.Show()
end

function LivePanel.OnLogout()
	StopLive()
	pendingCreate = false
	bankOpen = false
	heavyPending = false
	bagBaseline = nil
	gearBaseline = nil
	recent = {}
	sessionQuestProgress = {}
	sessionFocusQuestId = nil
	questCache = nil
	questOkCache = nil
end

function LivePanel.OnBankUpdated()
	if shown == true then
		Paint()
	end
end

function LivePanel.HideForShots()
	shownBeforeShots = LivePanel.IsShown() or (shown == true)
	shotsHidden = true
	StopLive()
end

function LivePanel.RestoreAfterShots()
	shotsHidden = false
	if shownBeforeShots and HiddenPref() ~= true then
		LivePanel.Show()
	end
	shownBeforeShots = false
end

function LivePanel.RefreshNow()
	if shown == true then
		if PlayerInCombat() then
			Paint()
			return
		end
		ScanHeavy()
	end
end

HuckLivePanel = LivePanel

_G.Huck_ToggleLivePanel = function()
	if HuckLivePanel ~= nil then
		HuckLivePanel.Toggle()
	end
end

_G.Huck_CaptureLiveScreenshot = function()
	if HuckShots ~= nil and HuckShots.IsRunning() == true then
		pcall(print, "Huck: live screenshot is paused while /huck shots is running.")
		return false
	end
	if HuckLivePanel ~= nil and HuckLivePanel.IsShown() then
		HuckLivePanel.RefreshNow()
	end
	if type(Screenshot) ~= "function" then
		pcall(print, "Huck: client Screenshot API is unavailable.")
		return false
	end
	After(0, function()
		SafeCall(Screenshot)
	end)
	return true
end
