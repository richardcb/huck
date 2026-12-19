local CALLER_ID = "Huck"
local REPEATED_FAILURE_MIN = 3
local REPEATED_FAILURE_RATE = 0.25
local LOG_SCAN_LIMIT = 25
local WINDOW_BEFORE_SECONDS = 3
local WINDOW_AFTER_SECONDS = 15
local LOGS_UPDATED_EVENT = "journalator_logs_updated"

local SPEND_SECTIONS = {
	{ section = "Taxis", source = "flight", evidenceKind = "journalator_taxi", kind = "money" },
	{ section = "TrainingCosts", source = "training", evidenceKind = "journalator_training", kind = "money" },
	{ section = "VendorRepairs", source = "repair", evidenceKind = "journalator_repair", kind = "money" },
	{ section = "Vendoring", source = "purchase", evidenceKind = "journalator_vendor", kind = "vendor", vendorType = "purchase" },
}

local GAIN_SECTIONS = {
	{ section = "Vendoring", source = "vendor_sale", evidenceKind = "journalator_vendor", kind = "vendor", vendorType = "sell" },
}

local ALL_SECTIONS = {
	SPEND_SECTIONS[1],
	SPEND_SECTIONS[2],
	SPEND_SECTIONS[3],
	SPEND_SECTIONS[4],
	GAIN_SECTIONS[1],
}

local injectedApi = nil
local logsUpdatedListeners = {}
local registeredEventBus = nil

local function NonNegativeInt(value)
	local num = HuckIdentity.StoreValue(value)
	if type(num) ~= "number" or num ~= num or num == math.huge or num == -math.huge then
		return nil
	end
	if num < 0 or math.floor(num) ~= num then
		return nil
	end
	return num
end

local function PositiveCopper(value)
	local num = HuckIdentity.StoreValue(value)
	if type(num) ~= "number" or num ~= num or num == math.huge or num == -math.huge then
		return nil
	end
	if num <= 0 then
		return nil
	end
	local rounded = math.floor(num + 0.5)
	if rounded <= 0 then
		return nil
	end
	return rounded
end

local function CleanItemName(value)
	local raw = HuckIdentity.StoreValue(value)
	if type(raw) ~= "string" then
		return nil
	end
	local out = raw
	out = string.gsub(out, "|c%x%x%x%x%x%x%x%x", "")
	out = string.gsub(out, "|c%x%x%x%x%x%x", "")
	out = string.gsub(out, "|r", "")
	out = string.gsub(out, "|H.-|h%[(.-)%]|h", "%1")
	out = string.gsub(out, "|H.-|h(.-)|h", "%1")
	out = string.gsub(out, "|H.-|h", "")
	out = string.gsub(out, "|T.-|t", "")
	out = string.gsub(out, "|A.-|a", "")
	out = string.gsub(out, "|K.-|k", "")
	out = string.gsub(out, "|n", " ")
	out = string.gsub(out, "|h", "")
	out = string.gsub(out, "|%a", "")
	out = string.gsub(out, "|", "")
	out = string.gsub(out, "[%c\127]", "")
	out = string.gsub(out, "%s+", " ")
	out = string.match(out, "^%s*(.-)%s*$") or ""
	if out == "" then
		return nil
	end
	return out
end

local function IsHuckDemo(opts)
	if type(opts) == "table" and opts.demo == true then
		return true
	end
	if type(opts) == "table" and opts.forExport == true then
		return false
	end
	if HuckShots ~= nil and type(HuckShots.IsDemo) == "function" then
		local ok, value = pcall(HuckShots.IsDemo)
		if ok and value == true then
			return true
		end
	end
	return false
end

local function ResolveRoot(opts)
	if type(opts) == "table" and opts.journalatorApi ~= nil then
		return opts.journalatorApi
	end
	if injectedApi ~= nil then
		return injectedApi
	end
	return Journalator
end

local function ResolveV1(opts)
	local root = ResolveRoot(opts)
	if not HuckIdentity.CanAccessTable(root) then
		return nil
	end
	local api = root.API
	if not HuckIdentity.CanAccessTable(api) then
		return nil
	end
	local v1 = api.v1
	if not HuckIdentity.CanAccessTable(v1) then
		return nil
	end
	if type(v1.GetRealmMeanSoldByItemName) ~= "function" then
		return nil
	end
	return v1
end

local function Available(opts)
	if IsHuckDemo(opts) then
		return false
	end
	return ResolveV1(opts) ~= nil
end

local function CallByName(v1, fnName, cleanName)
	local fn = v1[fnName]
	if type(fn) ~= "function" then
		return nil, false
	end
	local ok, result = pcall(fn, CALLER_ID, cleanName)
	if ok ~= true then
		return nil, false
	end
	return result, true
end

local function ReadCount(v1, fnName, cleanName)
	local raw, ok = CallByName(v1, fnName, cleanName)
	if ok ~= true then
		return nil, false
	end
	if raw == nil then
		return 0, true
	end
	local num = NonNegativeInt(raw)
	if num == nil then
		return nil, false
	end
	return num, true
end

local function GetItemHistory(itemName, opts)
	if IsHuckDemo(opts) then
		return nil
	end
	local v1 = ResolveV1(opts)
	if v1 == nil then
		return nil
	end
	local cleanName = CleanItemName(itemName)
	if cleanName == nil then
		return nil
	end

	local successCount, successValid = ReadCount(v1, "GetRealmSuccessCountByItemName", cleanName)
	local failureCount, failureValid = ReadCount(v1, "GetRealmFailureCountByItemName", cleanName)
	local lastSold = PositiveCopper(CallByName(v1, "GetRealmLastSoldByItemName", cleanName))
	local meanSold = PositiveCopper(CallByName(v1, "GetRealmMeanSoldByItemName", cleanName))
	local minSold = PositiveCopper(CallByName(v1, "GetRealmMinSoldByItemName", cleanName))
	local maxSold = PositiveCopper(CallByName(v1, "GetRealmMaxSoldByItemName", cleanName))
	local lastBought = PositiveCopper(CallByName(v1, "GetRealmLastBoughtByItemName", cleanName))
	local meanBought = PositiveCopper(CallByName(v1, "GetRealmMeanBoughtByItemName", cleanName))

	local hasCount = (type(successCount) == "number" and successCount > 0)
		or (type(failureCount) == "number" and failureCount > 0)

	if
		not hasCount
		and lastSold == nil
		and meanSold == nil
		and minSold == nil
		and maxSold == nil
		and lastBought == nil
		and meanBought == nil
	then
		return nil
	end

	local sellRate = nil
	if successValid == true and failureValid == true then
		local total = successCount + failureCount
		if total > 0 then
			sellRate = math.floor((successCount / total) * 1000 + 0.5) / 1000
		end
	end

	return {
		successCount = successCount,
		failureCount = failureCount,
		sellRate = sellRate,
		lastSold = lastSold,
		meanSold = meanSold,
		minSold = minSold,
		maxSold = maxSold,
		lastBought = lastBought,
		meanBought = meanBought,
	}
end

local function HasRepeatedFailures(history)
	if type(history) ~= "table" then
		return false
	end
	local succ = history.successCount
	local fails = history.failureCount
	if type(succ) ~= "number" or type(fails) ~= "number" or fails < REPEATED_FAILURE_MIN then
		return false
	end
	local rate = history.sellRate
	if type(rate) ~= "number" then
		return false
	end
	return rate < REPEATED_FAILURE_RATE
end

local function FiniteNumber(value)
	local num = HuckIdentity.StoreValue(value)
	if type(num) ~= "number" or num ~= num or num == math.huge or num == -math.huge then
		return nil
	end
	return num
end

local function SafeField(tbl, key)
	if not HuckIdentity.CanAccessTable(tbl) then
		return nil, false
	end
	local ok, value = pcall(function()
		return tbl[key]
	end)
	if not ok then
		return nil, false
	end
	return value, true
end

local function SafeLen(tbl)
	if not HuckIdentity.CanAccessTable(tbl) then
		return nil
	end
	local ok, len = pcall(function()
		return #tbl
	end)
	if not ok or type(len) ~= "number" or len < 0 then
		return nil
	end
	return len
end

local function ResolveLogs(opts)
	local root = ResolveRoot(opts)
	if not HuckIdentity.CanAccessTable(root) then
		return nil, nil
	end
	local logs = nil
	local state = SafeField(root, "State")
	if HuckIdentity.CanAccessTable(state) then
		local candidate = SafeField(state, "Logs")
		if HuckIdentity.CanAccessTable(candidate) then
			logs = candidate
		end
	end
	local getRange = nil
	local archiving = SafeField(root, "Archiving")
	if HuckIdentity.CanAccessTable(archiving) then
		local fn = SafeField(archiving, "GetRange")
		if type(fn) == "function" then
			getRange = fn
		end
	end
	return logs, getRange
end

local function LogsAvailable(opts)
	if IsHuckDemo(opts) then
		return false
	end
	local logs, getRange = ResolveLogs(opts)
	return logs ~= nil or getRange ~= nil
end

local function CleanIdentity(identity)
	if not HuckIdentity.CanAccessTable(identity) then
		return nil
	end
	local name = HuckIdentity.StoreValue(SafeField(identity, "name"))
	if type(name) ~= "string" or name == "" then
		return nil
	end
	local realm = HuckIdentity.StoreValue(SafeField(identity, "realm"))
	if type(realm) ~= "string" or realm == "" then
		realm = nil
	end
	local normalizedRealm = HuckIdentity.StoreValue(SafeField(identity, "normalizedRealm"))
	if type(normalizedRealm) ~= "string" or normalizedRealm == "" then
		normalizedRealm = nil
	end
	local unitRealm = HuckIdentity.StoreValue(SafeField(identity, "unitRealm"))
	if type(unitRealm) ~= "string" or unitRealm == "" then
		unitRealm = nil
	end
	if realm == nil and normalizedRealm == nil and unitRealm == nil then
		return nil
	end
	return {
		name = name,
		realm = realm,
		normalizedRealm = normalizedRealm,
		unitRealm = unitRealm,
	}
end

local function EntryMatchesIdentity(entry, cleanIdentity)
	if HuckIdentity == nil or type(HuckIdentity.Same) ~= "function" then
		return false
	end
	local src = SafeField(entry, "source")
	if not HuckIdentity.CanAccessTable(src) then
		return false
	end
	local charName = HuckIdentity.StoreValue(SafeField(src, "character"))
	local realmName = HuckIdentity.StoreValue(SafeField(src, "realm"))
	if type(charName) ~= "string" or charName == "" or type(realmName) ~= "string" or realmName == "" then
		return false
	end
	return HuckIdentity.Same(cleanIdentity, { name = charName, realm = realmName }) == true
end

local function EntryCopper(entry, spec)
	if spec.kind == "money" then
		local money = FiniteNumber(SafeField(entry, "money"))
		if money == nil or money <= 0 then
			return nil
		end
		return money
	end
	local vendorType = HuckIdentity.StoreValue(SafeField(entry, "vendorType"))
	if vendorType ~= spec.vendorType then
		return nil
	end
	local unitPrice = FiniteNumber(SafeField(entry, "unitPrice"))
	local count = FiniteNumber(SafeField(entry, "count"))
	if unitPrice == nil or count == nil or unitPrice <= 0 or count <= 0 then
		return nil
	end
	local total = math.floor((unitPrice * count) + 0.5)
	if total <= 0 then
		return nil
	end
	return total
end

local function SectionEntries(logs, getRange, section, rowServerTime)
	if logs ~= nil then
		local list, okField = SafeField(logs, section)
		if okField and list ~= nil then
			if HuckIdentity.CanAccessTable(list) then
				return list, false
			end
			return nil, false
		end
	end
	if type(getRange) == "function" then
		local since = rowServerTime > WINDOW_AFTER_SECONDS and (rowServerTime - WINDOW_AFTER_SECONDS) or 0
		local ok, list = pcall(getRange, since, section)
		if ok and HuckIdentity.CanAccessTable(list) then
			return list, true
		end
	end
	return nil, false
end

local function ScanBounds(list, len, fromGetRange)
	if len <= LOG_SCAN_LIMIT then
		return 1, len
	end
	if fromGetRange then
		return 1, LOG_SCAN_LIMIT
	end
	local firstEntry = SafeField(list, 1)
	local lastEntry = SafeField(list, len)
	local firstTime = HuckIdentity.CanAccessTable(firstEntry) and FiniteNumber(SafeField(firstEntry, "time")) or nil
	local lastTime = HuckIdentity.CanAccessTable(lastEntry) and FiniteNumber(SafeField(lastEntry, "time")) or nil
	if firstTime ~= nil and lastTime ~= nil and firstTime > lastTime then
		return 1, LOG_SCAN_LIMIT
	end
	return len - LOG_SCAN_LIMIT + 1, len
end

local function BetterCandidate(cand, best, rowServerTime)
	if best == nil then
		return true
	end
	local candDist = math.abs(cand.entryTime - rowServerTime)
	local bestDist = math.abs(best.entryTime - rowServerTime)
	if candDist ~= bestDist then
		return candDist < bestDist
	end
	local candAfter = cand.entryTime >= rowServerTime
	local bestAfter = best.entryTime >= rowServerTime
	if candAfter ~= bestAfter then
		return candAfter
	end
	if cand.entryTime ~= best.entryTime then
		return cand.entryTime < best.entryTime
	end
	return cand.idx < best.idx
end

local function MatchLedgerDelta(deltaCopper, rowServerTime, identity, consumedKeys, opts)
	if IsHuckDemo(opts) then
		return nil
	end
	local delta = FiniteNumber(deltaCopper)
	local rowTime = FiniteNumber(rowServerTime)
	if delta == nil or delta == 0 or rowTime == nil then
		return nil
	end
	local cleanIdentity = CleanIdentity(identity)
	if cleanIdentity == nil then
		return nil
	end
	local logs, getRange = ResolveLogs(opts)
	if logs == nil and getRange == nil then
		return nil
	end
	local specs = delta < 0 and SPEND_SECTIONS or GAIN_SECTIONS
	local targetCopper = delta < 0 and -delta or delta
	local minTime = rowTime - WINDOW_BEFORE_SECONDS
	local maxTime = rowTime + WINDOW_AFTER_SECONDS
	local best = nil

	local hasConsumed = HuckIdentity.CanAccessTable(consumedKeys)
	local s = 1
	while s <= #specs do
		local spec = specs[s]
		local list, fromGetRange = SectionEntries(logs, getRange, spec.section, rowTime)
		local len = SafeLen(list)
		if len ~= nil and len > 0 then
			local firstIdx, lastIdx = ScanBounds(list, len, fromGetRange)
			local slotCounts = {}
			local idx = firstIdx
			while idx <= lastIdx do
				local entry = SafeField(list, idx)
				if HuckIdentity.CanAccessTable(entry) then
					local entryTime = FiniteNumber(SafeField(entry, "time"))
					if entryTime ~= nil and entryTime >= minTime and entryTime <= maxTime then
						local copper = EntryCopper(entry, spec)
						if copper == targetCopper and EntryMatchesIdentity(entry, cleanIdentity) then
							local baseKey = spec.section .. ":" .. spec.source .. ":" .. tostring(entryTime) .. ":" .. tostring(targetCopper)
							local ord = (slotCounts[baseKey] or 0) + 1
							slotCounts[baseKey] = ord
							local matchKey = baseKey .. ":" .. tostring(ord)
							if not hasConsumed or SafeField(consumedKeys, matchKey) ~= true then
								if best ~= nil and best.source ~= spec.source then
									return nil
								end
								local cand = {
									source = spec.source,
									evidenceKind = spec.evidenceKind,
									matchKey = matchKey,
									entryTime = entryTime,
									idx = ord,
								}
								if BetterCandidate(cand, best, rowTime) then
									best = cand
								end
							end
						end
					end
				end
				idx = idx + 1
			end
		end
		s = s + 1
	end

	if best == nil then
		return nil
	end
	return best.source, "medium", best.evidenceKind, best.matchKey
end

local function SnapshotExistingMatchKeys(identity, opts)
	local keys = {}
	if IsHuckDemo(opts) then
		return keys
	end
	local cleanIdentity = CleanIdentity(identity)
	if cleanIdentity == nil then
		return keys
	end
	local logs, getRange = ResolveLogs(opts)
	if logs == nil and getRange == nil then
		return keys
	end
	local s = 1
	while s <= #ALL_SECTIONS do
		local spec = ALL_SECTIONS[s]
		local list, fromGetRange = SectionEntries(logs, getRange, spec.section, 0)
		local len = SafeLen(list)
		if len ~= nil and len > 0 then
			local firstIdx, lastIdx = ScanBounds(list, len, fromGetRange)
			local slotCounts = {}
			local idx = firstIdx
			while idx <= lastIdx do
				local entry = SafeField(list, idx)
				if HuckIdentity.CanAccessTable(entry) then
					local entryTime = FiniteNumber(SafeField(entry, "time"))
					local copper = entryTime ~= nil and EntryCopper(entry, spec) or nil
					if copper ~= nil and EntryMatchesIdentity(entry, cleanIdentity) then
						local baseKey = spec.section .. ":" .. spec.source .. ":" .. tostring(entryTime) .. ":" .. tostring(copper)
						local ord = (slotCounts[baseKey] or 0) + 1
						slotCounts[baseKey] = ord
						keys[baseKey .. ":" .. tostring(ord)] = true
					end
				end
				idx = idx + 1
			end
		end
		s = s + 1
	end
	return keys
end

local function NotifyLogsUpdated()
	local i = 1
	while i <= #logsUpdatedListeners do
		local fn = logsUpdatedListeners[i]
		if type(fn) == "function" then
			pcall(fn)
		end
		i = i + 1
	end
end

local function WatchLogsUpdated()
	if not HuckIdentity.CanAccessTable(Auctionator) then
		return false
	end
	local eventBus = SafeField(Auctionator, "EventBus")
	if not HuckIdentity.CanAccessTable(eventBus) then
		return false
	end
	if registeredEventBus == eventBus then
		return true
	end
	local register = SafeField(eventBus, "Register")
	if type(register) ~= "function" then
		return false
	end
	local listener = {}
	function listener:ReceiveEvent(eventName)
		if eventName ~= nil and eventName ~= LOGS_UPDATED_EVENT then
			return
		end
		NotifyLogsUpdated()
	end
	local ok = pcall(register, eventBus, listener, { LOGS_UPDATED_EVENT })
	if ok then
		registeredEventBus = eventBus
		return true
	end
	return false
end

local function OnLogsUpdated(fn)
	if type(fn) ~= "function" then
		return false
	end
	local i = 1
	while i <= #logsUpdatedListeners do
		if logsUpdatedListeners[i] == fn then
			WatchLogsUpdated()
			return true
		end
		i = i + 1
	end
	logsUpdatedListeners[#logsUpdatedListeners + 1] = fn
	WatchLogsUpdated()
	return true
end

local function SetAPI(mockApi)
	injectedApi = mockApi
	if mockApi ~= nil then
		WatchLogsUpdated()
	end
end

HuckJournalator = {
	CALLER_ID = CALLER_ID,
	REPEATED_FAILURE_MIN = REPEATED_FAILURE_MIN,
	REPEATED_FAILURE_RATE = REPEATED_FAILURE_RATE,
	LOGS_UPDATED_EVENT = LOGS_UPDATED_EVENT,
	Available = Available,
	LogsAvailable = LogsAvailable,
	GetItemHistory = GetItemHistory,
	MatchLedgerDelta = MatchLedgerDelta,
	SnapshotExistingMatchKeys = SnapshotExistingMatchKeys,
	HasRepeatedFailures = HasRepeatedFailures,
	CleanItemName = CleanItemName,
	OnLogsUpdated = OnLogsUpdated,
	WatchLogsUpdated = WatchLogsUpdated,
	SetAPI = SetAPI,
}

if HuckLedgerCapture ~= nil and type(HuckLedgerCapture.ReconcileUnknownWithJournalator) == "function" then
	OnLogsUpdated(HuckLedgerCapture.ReconcileUnknownWithJournalator)
end
