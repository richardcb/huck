local SCHEMA_VERSION = 1
local STALE_DAYS = 7
local AH_CUT = 5
local MAX_ITEMS = 80
local EFFORT_VENDOR = 8
local EFFORT_AH = 25
local EFFORT_DISENCHANT = 12
local EFFORT_MATERIAL_LISTING = 15
local DEFAULT_LISTING_MIN = 100
local ENCHANTING_SKILL_ID = 333
local DISENCHANT_SPELL_ID = 13262
local CLASS_WEAPON = 2
local CLASS_ARMOR = 4
local CLASS_RECIPE = 9
local CLASS_QUEST = 12
local ITEM_H = 58
local ITEM_NOTE_H = 68
local GROUP_H = 26
local TABLE_W = 556
local TABLE_PAD = 12
local GRID_W = 518
local COL_ITEM = 0
local COL_ITEM_W = 248
local COL_VERDICT = 252
local COL_VERDICT_W = 92
local COL_VALUE = 348
local COL_VALUE_W = 114
local COL_CONF = 466
local COL_CONF_W = 52
local CHIP_W = 80
local NAME_MAX = 194
local ICON_TEXT_X = 46
local HEAD_H = 26
local FILTER_Y = -10
local TABLE_TOP = 72
local FOLLOW_H = 84
local DETAIL_VIEW_ROWS = 6

local Advice = {
	verdictFilter = "all",
	location = "both",
	allowWithoutPrices = false,
	forceEmpty = false,
	computeCount = 0,
	lastModel = nil,
	lastExport = nil,
	ownedCounts = {},
	selectedKey = nil,
	selectedItem = nil,
	views = nil,
	scrollOffset = 0,
	tableOverride = nil,
	inject = nil,
	upgradeWatch = false,
}

local Theme = HuckTheme
local TEXT = Theme.TEXT
local MUTED = Theme.MUTED
local GREEN = Theme.POSITIVE
local MAX_VIEW_H = 392
local DE_COL = Theme.VERDICT_DE_FG
local AH_COL = Theme.VERDICT_AH_FG
local VENDOR_COL = Theme.VERDICT_VENDOR_FG
local QUALITY = Theme.QUALITY
local VERDICT_ORDER = { "disenchant", "ah", "vendor", "keep" }
local LOC_ORDER = { bags = 1, bank = 2, gear = 3 }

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

local function Floor(value)
	if type(value) ~= "number" then
		return nil
	end
	if value >= 0 then
		return math.floor(value)
	end
	return -math.floor(-value)
end

local function SetText(fs, text)
	Theme.SetText(fs, text)
end

local function SetColor(fs, rgb)
	Theme.SetColor(fs, rgb)
end

local function SetShown(frame, on)
	if frame == nil then
		return
	end
	if on then
		if frame.Show then
			frame:Show()
		end
	elseif frame.Hide then
		frame:Hide()
	end
end

local function SplitCopper(copper)
	local n = Floor(copper)
	if n == nil then
		return nil
	end
	local neg = n < 0
	if neg then
		n = -n
	end
	return math.floor(n / 10000), math.floor((n % 10000) / 100), n % 100, neg
end

local function CopperShort(copper)
	if type(copper) ~= "number" then
		return "—"
	end
	local g, s, c = SplitCopper(copper)
	if g == nil then
		return "—"
	end
	if g > 0 then
		return tostring(g) .. "g " .. string.format("%02d", s) .. "s"
	end
	if s > 0 then
		return tostring(s) .. "s " .. string.format("%02d", c) .. "c"
	end
	return tostring(c) .. "c"
end

local function PaintMoney(row, copper, opts)
	opts = opts or {}
	if opts.missing == nil then
		opts.missing = "n/a"
	end
	Theme.PaintMoney(row, copper, opts)
end

local function LayoutMoneyRight(row, anchor, relative, x, y)
	Theme.PlaceMoneyRight(row, anchor, relative or "RIGHT", x, y)
end

local function ClampScroll(value, minV, maxV)
	if type(value) ~= "number" then
		value = 0
	end
	if type(minV) ~= "number" then
		minV = 0
	end
	if type(maxV) ~= "number" then
		maxV = 0
	end
	if value < minV then
		return minV
	end
	if value > maxV then
		return maxV
	end
	return value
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

local function ShownLocation(location)
	return location == "bags" or location == "bank"
end

local function BindState(item, location)
	if type(item) == "table" then
		if item.bound == true then
			return true
		end
		if item.bound == false then
			return false
		end
	end
	if location == "gear" then
		return true
	end
	return nil
end

local function BindKey(bound)
	if bound == true then
		return "true"
	end
	if bound == false then
		return "false"
	end
	return "unknown"
end

local function ClassID(item)
	if type(item) ~= "table" then
		return nil
	end
	if type(item.classID) == "number" then
		return item.classID
	end
	if type(item.classId) == "number" then
		return item.classId
	end
	if type(item.type) == "number" then
		return item.type
	end
	return nil
end

local function LookupClassID(itemId)
	if type(itemId) ~= "number" or C_Item == nil or type(C_Item.GetItemInfoInstant) ~= "function" then
		return nil
	end
	local packed = { pcall(C_Item.GetItemInfoInstant, itemId) }
	if packed[1] ~= true then
		return nil
	end
	return HuckIdentity.StoreValue(packed[7])
end

local function ResolveClassID(item, current)
	if type(current) == "number" then
		return current
	end
	local classID = ClassID(item)
	if type(classID) == "number" then
		return classID
	end
	if type(item) == "table" then
		return LookupClassID(item.itemId)
	end
	return nil
end

local function ApplyClassFlags(group)
	if type(group) ~= "table" then
		return
	end
	if group.classID == CLASS_RECIPE then
		group.recipe = true
	end
	if group.classID == CLASS_QUEST then
		group.quest = true
	end
end

local function ItemName(itemId, fallbackLink, stored)
	if type(stored) == "string" and stored ~= "" then
		return stored
	end
	if C_Item ~= nil and type(C_Item.GetItemNameByID) == "function" and type(itemId) == "number" then
		local name = HuckIdentity.StoreValue(SafeCall(C_Item.GetItemNameByID, itemId))
		if type(name) == "string" and name ~= "" then
			return name
		end
	end
	if C_Item ~= nil and type(C_Item.GetItemInfo) == "function" and type(itemId) == "number" then
		local name = HuckIdentity.StoreValue(SafeCall(C_Item.GetItemInfo, itemId))
		if type(name) == "string" and name ~= "" then
			return name
		end
	end
	if type(fallbackLink) == "string" then
		local named = string.match(fallbackLink, "%[(.-)%]")
		if type(named) == "string" and named ~= "" then
			return named
		end
	end
	if type(itemId) == "number" then
		return "Item " .. tostring(Floor(itemId))
	end
	return "Item"
end

local function EffectiveAge(storedAge, prices, now, snapshot)
	if type(storedAge) ~= "number" then
		return nil
	end
	local captured = nil
	if type(prices) == "table" and type(prices.cachedServerTime) == "number" then
		captured = prices.cachedServerTime
	elseif type(snapshot) == "table" and type(snapshot.serverTime) == "number" then
		captured = snapshot.serverTime
	end
	if type(now) == "number" and type(captured) == "number" then
		local extra = (now - captured) / 86400
		if extra > 0 then
			return storedAge + extra
		end
	end
	return storedAge
end

local function FormatAge(age)
	if type(age) ~= "number" then
		return nil
	end
	if age < 1 then
		local hours = math.floor(age * 24 + 0.5)
		if hours <= 0 then
			return "0h"
		end
		return tostring(hours) .. "h"
	end
	local days = math.floor(age * 10 + 0.5) / 10
	if days == math.floor(days) then
		return tostring(math.floor(days)) .. "d"
	end
	return string.format("%.1fd", days)
end

local function AhNet(unit, count)
	if type(unit) ~= "number" or type(count) ~= "number" then
		return nil
	end
	local each = math.floor(unit * (100 - AH_CUT) / 100)
	return each * count
end

local function CopyInject(opts)
	local out = {}
	if type(opts) == "table" then
		local k, v = next(opts)
		while k ~= nil do
			out[k] = v
			k, v = next(opts, k)
		end
	end
	local inject = Advice.inject
	if type(inject) == "table" then
		local ik, iv = next(inject)
		while ik ~= nil do
			if out[ik] == nil then
				out[ik] = iv
			end
			ik, iv = next(inject, ik)
		end
	end
	return out
end

local function EffortSeconds(kind, opts, materialsListed)
	local effort = opts and opts.effort
	if kind == "vendor" then
		if type(effort) == "table" and type(effort.vendor) == "number" then
			return effort.vendor
		end
		return EFFORT_VENDOR
	end
	if kind == "ah" then
		if type(effort) == "table" and type(effort.ah) == "number" then
			return effort.ah
		end
		return EFFORT_AH
	end
	local base = EFFORT_DISENCHANT
	if type(effort) == "table" and type(effort.disenchant) == "number" then
		base = effort.disenchant
	end
	if materialsListed == true then
		local extra = EFFORT_MATERIAL_LISTING
		if type(effort) == "table" and type(effort.materialListing) == "number" then
			extra = effort.materialListing
		end
		return base + extra
	end
	return base
end

-- Vendor prices read so far, by item id. A vendor price never changes, and
-- the client answers nil for an item it has not loaded yet (most of them, in
-- the first second after login), so a price read once stands for the session.
Advice.sellSeen = {}

function Advice.RememberSellValues(prices)
	if type(prices) ~= "table" or type(prices.items) ~= "table" then
		return
	end
	local i = 1
	while i <= #prices.items do
		local row = prices.items[i]
		if
			type(row) == "table"
			and type(row.itemId) == "number"
			and type(row.sellValue) == "number"
			and row.sellValue >= 0
			and Advice.sellSeen[row.itemId] == nil
		then
			Advice.sellSeen[row.itemId] = row.sellValue
		end
		i = i + 1
	end
end

function Advice.ReadSellValue(itemId, opts)
	opts = opts or {}
	if type(opts.sellValues) == "table" and opts.sellValues[itemId] ~= nil then
		local injected = opts.sellValues[itemId]
		if injected == false then
			return nil, "inaccessible"
		end
		if type(injected) == "number" then
			if injected > 0 then
				return injected, "positive"
			end
			if injected == 0 then
				return 0, "zero"
			end
		end
		return nil, "missing"
	end
	if opts.sellValueVerified == false then
		return nil, "missing"
	end
	if type(itemId) ~= "number" or C_Item == nil or type(C_Item.GetItemInfo) ~= "function" then
		return nil, "inaccessible"
	end
	local ok, sell = pcall(function()
		local _, _, _, _, _, _, _, _, _, _, sellPrice = C_Item.GetItemInfo(itemId)
		return sellPrice
	end)
	if ok ~= true then
		return nil, "inaccessible"
	end
	sell = HuckIdentity.StoreValue(sell)
	if sell == nil then
		local seen = Advice.sellSeen[itemId]
		if type(seen) == "number" then
			if seen > 0 then
				return seen, "positive"
			end
			return 0, "zero"
		end
		return nil, "missing"
	end
	if type(sell) ~= "number" then
		return nil, "inaccessible"
	end
	if sell > 0 then
		Advice.sellSeen[itemId] = sell
		return sell, "positive"
	end
	if sell == 0 then
		Advice.sellSeen[itemId] = 0
		return 0, "zero"
	end
	return nil, "missing"
end

local function ListingCutAndDeposit(itemId, opts)
	opts = opts or {}
	local cut = opts.cutPercent
	if type(cut) ~= "number" then
		cut = AH_CUT
	end
	local deposit
	if type(opts.deposits) == "table" then
		deposit = opts.deposits[itemId]
		if deposit == nil then
			deposit = opts.deposits.default
		end
	end
	if type(opts.depositCopper) == "number" then
		deposit = opts.depositCopper
	end
	if type(deposit) ~= "number" then
		deposit = 0
	end
	return cut, deposit, nil
end

local function ListingNet(unit, count, cutPercent, depositOnce)
	if type(unit) ~= "number" or type(count) ~= "number" then
		return nil
	end
	if type(cutPercent) ~= "number" or type(depositOnce) ~= "number" then
		return nil
	end
	return math.floor(unit * (100 - cutPercent) / 100) * count - depositOnce
end

local function BuildQuote(itemId, priceRow, prices, now, snapshot, opts)
	local quote = {
		unitPrice = nil,
		age = nil,
		sellValue = nil,
		sellValueState = "missing",
		auctionFromCache = false,
		sellValueSource = nil,
	}
	if type(prices) == "table" and prices.fromCache == true then
		quote.auctionFromCache = true
	end
	if type(priceRow) == "table" then
		if type(priceRow.unitPrice) == "number" then
			quote.unitPrice = priceRow.unitPrice
		end
		if type(priceRow.age) == "number" then
			quote.age = EffectiveAge(priceRow.age, prices, now, snapshot)
		end
		if type(priceRow.sellValue) == "number" then
			quote.sellValue = priceRow.sellValue
		end
		if type(priceRow.sellValueState) == "string" then
			quote.sellValueState = priceRow.sellValueState
		end
	end
	local sellValue, sellState = Advice.ReadSellValue(itemId, opts)
	if type(sellState) == "string" then
		quote.sellValueState = sellState
	end
	if type(sellValue) == "number" then
		quote.sellValue = sellValue
		if type(opts.sellValues) == "table" and opts.sellValues[itemId] ~= nil then
			quote.sellValueSource = "injected"
		elseif opts.sellValueVerified ~= false then
			quote.sellValueSource = "game"
		end
	end
	return quote
end

local function EnchantingSkill(snapshot)
	if type(snapshot) == "table" and type(snapshot.skills) == "table" then
		local i = 1
		while i <= #snapshot.skills do
			local row = snapshot.skills[i]
			if type(row) == "table" and row.skillId == ENCHANTING_SKILL_ID and type(row.rank) == "number" then
				return row.rank, row.maxRank
			end
			i = i + 1
		end
	end
	if not (C_SkillInfo and C_SkillInfo.GetNumSkillLines and C_SkillInfo.GetSkillLineInfo) then
		return nil, nil
	end
	local num = HuckIdentity.StoreValue(SafeCall(C_SkillInfo.GetNumSkillLines))
	if type(num) ~= "number" then
		return nil, nil
	end
	local index = 1
	while index <= num do
		local info = SafeCall(C_SkillInfo.GetSkillLineInfo, index)
		if type(info) == "table" then
			local skillId = HuckIdentity.StoreValue(info.skillID)
			if skillId == ENCHANTING_SKILL_ID then
				return HuckIdentity.StoreValue(info.rank), HuckIdentity.StoreValue(info.maxRank)
			end
		end
		index = index + 1
	end
	return nil, nil
end

local function DisenchantKnown()
	if type(IsSpellKnown) == "function" then
		local known = HuckIdentity.StoreValue(SafeCall(IsSpellKnown, DISENCHANT_SPELL_ID))
		return known == true
	end
	return false
end

local function TableLib()
	if type(HuckDisenchantTable) == "table" then
		return HuckDisenchantTable
	end
	return nil
end

local function AuctionRouteAvailable(quote)
	if type(quote) ~= "table" or type(quote.unitPrice) ~= "number" then
		return false, "no_quote"
	end
	if type(quote.age) ~= "number" then
		return false, "unknown_age"
	end
	if quote.age >= STALE_DAYS then
		return false, "stale"
	end
	return true, nil
end

local function MaterialSaleNet(quote, itemId, qty, opts)
	if type(qty) ~= "number" then
		return nil, nil, quote
	end
	if AuctionRouteAvailable(quote) then
		local cut, deposit, why = ListingCutAndDeposit(itemId, opts)
		if why == nil then
			local net = ListingNet(quote.unitPrice, qty, cut, deposit)
			if type(net) == "number" then
				local vendorNet
				if quote.sellValueState == "positive" and type(quote.sellValue) == "number" then
					vendorNet = quote.sellValue * qty
				end
				if type(vendorNet) == "number" and vendorNet > net then
					return vendorNet, "vendor", quote
				end
				return net, "ah", quote
			end
		end
	end
	if quote.sellValueState == "positive" and type(quote.sellValue) == "number" then
		return quote.sellValue * qty, "vendor", quote
	end
	if quote.sellValueState == "zero" then
		return 0, "vendor", quote
	end
	return nil, nil, quote
end

local function WeakerQuote(current, candidate)
	if type(candidate) ~= "table" then
		return current
	end
	if type(current) ~= "table" then
		return candidate
	end
	local currentAge = current.age
	local candidateAge = candidate.age
	if type(currentAge) ~= "number" then
		return current
	end
	if type(candidateAge) ~= "number" then
		return candidate
	end
	if candidateAge > currentAge then
		return candidate
	end
	return current
end

local function ExpectedDisenchant(yields, quoteMap, count, opts)
	opts = opts or {}
	if type(yields) ~= "table" or #yields == 0 then
		return nil, "no_yields", nil, false
	end
	local expected = 0
	local materialsListed = false
	local weakest
	local i = 1
	while i <= #yields do
		local row = yields[i]
		if type(row) == "table" and type(row.itemId) == "number" and type(row.chance) == "number" then
			local quote = quoteMap[row.itemId]
			if type(quote) ~= "table" then
				return nil, "missing_material_price", weakest, materialsListed
			end
			local minQty = row.min
			local maxQty = row.max
			if type(minQty) ~= "number" then
				minQty = 1
			end
			if type(maxQty) ~= "number" then
				maxQty = minQty
			end
			local avg = ((minQty + maxQty) / 2) * row.chance
			local net, route, used = MaterialSaleNet(quote, row.itemId, avg, opts)
			if type(net) ~= "number" then
				return nil, "missing_material_price", weakest, materialsListed
			end
			if route == "ah" then
				materialsListed = true
			end
			weakest = WeakerQuote(weakest, used)
			expected = expected + net
		end
		i = i + 1
	end
	if type(count) ~= "number" or count < 1 then
		count = 1
	end
	return math.floor(expected * count + 0.5), nil, weakest, materialsListed
end

local function AddOwned(groups, item, location)
	if type(item) ~= "table" or type(item.itemId) ~= "number" then
		return
	end
	if not ShownLocation(location) then
		return
	end
	local bound = BindState(item, location)
	local key = tostring(item.itemId) .. "\0" .. location .. "\0" .. BindKey(bound)
	local group = groups[key]
	local qty = item.count
	if type(qty) ~= "number" or qty <= 0 then
		qty = 1
	end
	if group == nil then
		group = {
			itemId = item.itemId,
			location = location,
			bound = bound,
			count = 0,
			quality = item.quality,
			link = item.link,
			links = {},
			name = item.name,
			itemLevel = item.itemLevel,
			classID = ClassID(item),
			requiredSkill = item.requiredSkill,
			eligibility = item.eligibility,
			readiness = item.readiness,
			ready = item.ready,
			failed = item.failed,
			quest = false,
			protected = false,
			fromCache = item.fromCache == true,
		}
		groups[key] = group
		groups[#groups + 1] = group
	end
	group.count = group.count + qty
	if item.questItem == true or item.isQuestItem == true then
		group.quest = true
	end
	if item.protected == true then
		group.protected = true
	end
	if type(item.link) == "string" and item.link ~= "" then
		local seen = false
		local l = 1
		while l <= #group.links do
			if group.links[l] == item.link then
				seen = true
				break
			end
			l = l + 1
		end
		if seen ~= true then
			group.links[#group.links + 1] = item.link
		end
		if type(group.link) ~= "string" or group.link == "" then
			group.link = item.link
		end
	end
	if type(group.quality) ~= "number" and type(item.quality) == "number" then
		group.quality = item.quality
	end
	if type(group.itemLevel) ~= "number" and type(item.itemLevel) == "number" then
		group.itemLevel = item.itemLevel
	end
	if type(group.requiredSkill) ~= "number" and type(item.requiredSkill) == "number" then
		group.requiredSkill = item.requiredSkill
	end
	if item.ready == false or item.readiness == "pending" then
		group.ready = false
		group.readiness = "pending"
	end
	if item.failed == true or item.readiness == "failed" then
		group.failed = true
		group.readiness = "failed"
	end
	group.classID = ResolveClassID(item, group.classID)
	ApplyClassFlags(group)
end

local function CollectOwned(snapshot)
	local groups = {}
	if type(snapshot) ~= "table" then
		return groups
	end
	local function walk(section, location)
		if type(section) ~= "table" or type(section.items) ~= "table" then
			return
		end
		local cached = section.fromCache == true
		local i = 1
		while i <= #section.items do
			AddOwned(groups, section.items[i], location)
			if cached and groups[#groups] ~= nil then
				groups[#groups].fromCache = true
			end
			i = i + 1
		end
	end
	walk(snapshot.bags, "bags")
	walk(snapshot.bank, "bank")
	return groups
end

local function Readiness(group)
	if group.failed == true or group.readiness == "failed" then
		return "failed", false, true
	end
	if group.readiness == "pending" or group.ready == false then
		return "pending", false, false
	end
	if group.ready == true or group.readiness == "ready" then
		return "ready", true, false
	end
	return "ready", true, false
end

local function UsefulGear(group)
	local classID = group.classID
	if type(classID) == "number" and classID ~= CLASS_WEAPON and classID ~= CLASS_ARMOR then
		return false
	end
	local quality = group.quality
	if type(quality) == "number" then
		return quality >= 2
	end
	return true
end

local function AddReason(reasons, text)
	if type(text) ~= "string" or text == "" then
		return
	end
	reasons[#reasons + 1] = text
end

local function WearableGear(group)
	return group.classID == CLASS_WEAPON or group.classID == CLASS_ARMOR
end

local function GainState(api, link)
	if type(api.GetGain) ~= "function" or type(api.UPGRADE_GAIN) ~= "number" then
		return "unknown"
	end
	local lines = 1
	if type(api.GetSpecLines) == "function" then
		local okLines, list = pcall(api.GetSpecLines)
		if okLines == true and type(list) == "table" and #list > 0 then
			lines = #list
		end
	end
	local state = "none"
	local line = 1
	while line <= lines do
		local ok, gain, loading = pcall(api.GetGain, link, line, { carried = true })
		if ok ~= true or loading == true then
			return "unknown"
		end
		if type(gain) == "number" then
			if gain >= api.UPGRADE_GAIN then
				return "upgrade"
			end
		elseif gain == nil then
			local okLater, later, laterLoading = pcall(api.GetGain, link, line, { carried = true, later = true })
			if okLater ~= true or laterLoading == true then
				return "unknown"
			end
			if type(later) == "number" and later >= api.UPGRADE_GAIN then
				state = "later"
			end
		else
			return "unknown"
		end
		line = line + 1
	end
	return state
end

local function UpgradeStatus(group, opts)
	if type(opts) == "table" and type(opts.upgradeStatus) == "table" then
		local forced = opts.upgradeStatus[group.itemId]
		if type(forced) == "string" then
			return forced
		end
	end
	if UsefulGear(group) ~= true then
		return "none"
	end
	if WearableGear(group) ~= true then
		return "none"
	end
	local api = ForeverLevelingBiS_API
	if type(api) ~= "table" or type(api.IsUpgrade) ~= "function" then
		return "unavailable"
	end
	local links = group.links
	if type(links) ~= "table" or #links == 0 then
		if type(group.link) == "string" and group.link ~= "" then
			links = { group.link }
		else
			return "unsupported"
		end
	end
	local sawUpgrade = false
	local sawLater = false
	local sawUnknown = false
	local i = 1
	while i <= #links do
		local link = links[i]
		if type(link) ~= "string" or link == "" then
			return "unsupported"
		end
		local ok, result = pcall(api.IsUpgrade, link)
		if ok ~= true then
			return "unsupported"
		end
		if result == true then
			sawUpgrade = true
		else
			-- IsUpgrade false can mean "not an upgrade", "still loading" or "bag arrows
			-- are switched off". GetGain tells those apart.
			local state = GainState(api, link)
			if state == "upgrade" then
				sawUpgrade = true
			elseif state == "later" then
				sawLater = true
			elseif state == "unknown" then
				sawUnknown = true
			end
		end
		i = i + 1
	end
	if sawUpgrade then
		return "upgrade"
	end
	if sawUnknown then
		return "ambiguous"
	end
	if sawLater then
		return "later"
	end
	return "none"
end

local function SkillCopperFor(kind, rank, maxRank, opts)
	if type(rank) ~= "number" or type(maxRank) ~= "number" then
		return 0, "rank_unknown"
	end
	if rank >= maxRank then
		return 0, "capped"
	end
	local credit = opts.skillCredit
	if type(credit) ~= "table" then
		return 0, "skill_up_unattributed"
	end
	local row = credit[kind]
	if type(row) ~= "table" then
		return 0, "skill_up_unattributed"
	end
	if type(row.expectedSkillPoints) ~= "number" or type(row.copperPerSkillPoint) ~= "number" then
		return 0, "skill_up_unattributed"
	end
	return row.copperPerSkillPoint * row.expectedSkillPoints, nil
end

local function ScoreAction(action)
	if type(action) ~= "table" then
		return
	end
	if action.available == true and type(action.effortSeconds) == "number" and action.effortSeconds > 0 then
		local net = action.netCopper or 0
		local skill = action.skillCopper or 0
		local rate = action.copperPerSecond
		if type(rate) ~= "number" or rate < 0 then
			rate = 0
		end
		action.score = net + skill - action.effortSeconds * rate
	end
end

local function BetterAction(a, b)
	if type(a) ~= "table" or a.available ~= true then
		return false
	end
	if type(b) ~= "table" or b.available ~= true then
		return true
	end
	local as = a.score or 0
	local bs = b.score or 0
	if as ~= bs then
		return as > bs
	end
	local an = a.netCopper or 0
	local bn = b.netCopper or 0
	if an ~= bn then
		return an > bn
	end
	return false
end

local function ListingMinOf(opts)
	local minCopper = opts.listingMinCopper
	if type(minCopper) ~= "number" then
		minCopper = 0
	end
	return minCopper
end

local function BuildVendorAction(quote, qty, opts)
	local action = {
		kind = "vendor",
		effortSeconds = EffortSeconds("vendor", opts),
		skillCopper = 0,
		available = false,
	}
	if quote.sellValueState == "inaccessible" then
		action.unavailableReason = "sell_value_inaccessible"
		return action
	end
	if quote.sellValueState == "missing" then
		action.unavailableReason = "sell_value_unverified"
		return action
	end
	if quote.sellValueState == "zero" then
		action.unavailableReason = "sell_value_zero"
		action.netCopper = 0
		return action
	end
	if quote.sellValueState == "positive" and type(quote.sellValue) == "number" and type(qty) == "number" then
		action.netCopper = quote.sellValue * qty
		action.available = true
		return action
	end
	action.unavailableReason = "sell_value_unverified"
	return action
end

local function BuildAuctionAction(quote, group, qty, opts)
	local action = {
		kind = "ah",
		effortSeconds = EffortSeconds("ah", opts),
		skillCopper = 0,
		available = false,
	}
	if group.bound ~= false then
		if group.bound == true then
			action.unavailableReason = "soulbound"
		else
			action.unavailableReason = "unknown_binding"
		end
		return action
	end
	local ok, why = AuctionRouteAvailable(quote)
	if ok ~= true then
		action.unavailableReason = why
		return action
	end
	local cut, deposit, gap = ListingCutAndDeposit(group.itemId, opts)
	if gap ~= nil then
		action.unavailableReason = gap
		return action
	end
	local net = ListingNet(quote.unitPrice, qty, cut, deposit)
	action.depositCopper = deposit
	action.netCopper = net
	action.ahCopper = quote.unitPrice * qty
	action.available = true
	return action
end

local IT = {}

function IT.ContextFor(group, opts)
	if HuckItemTree == nil or type(HuckItemTree.GetContext) ~= "function" then
		return nil
	end
	if type(group) ~= "table" then
		return nil
	end
	return HuckItemTree.GetContext(group.itemId, group.link, opts)
end

function IT.UpToTarget(it)
	if type(it) ~= "table" or it.never == true then
		return nil
	end
	if type(it.upTo) == "number" and it.upTo > 0 then
		return it.upTo
	end
	return nil
end

function IT.FormatUpToParts(parts, withCounts)
	if type(parts) ~= "table" then
		return nil
	end
	local order = { "crates", "route", "stock", "quests" }
	local out = {}
	local i = 1
	while i <= #order do
		local key = order[i]
		local value = parts[key]
		if type(value) == "number" and value > 0 then
			if withCounts == true then
				out[#out + 1] = key .. ": " .. tostring(value)
			else
				out[#out + 1] = key
			end
		end
		i = i + 1
	end
	if #out == 0 then
		return nil
	end
	return table.concat(out, ", ")
end

function IT.UpToReason(it)
	local text = "ItemTree: keep up to " .. tostring(it.upTo)
	local detail = IT.FormatUpToParts(it.upToParts, true)
	if detail ~= nil then
		text = text .. " (" .. detail .. ")"
	end
	return text
end

function IT.ConfirmedReasons(it)
	local out = {}
	if type(it) ~= "table" or it.never == true then
		return out
	end
	if it.always == true then
		out[#out + 1] = "always keep"
	end
	if it.tool == true then
		out[#out + 1] = "tool"
	end
	if type(it.questStarts) == "table" and #it.questStarts > 0 then
		out[#out + 1] = "starts quest"
	end
	if type(it.questNeeds) == "table" and #it.questNeeds > 0 and it.staleQuest ~= true and it.questPredicted ~= true then
		out[#out + 1] = "quest"
	end
	if type(it.crateVerdict) == "string" and it.crateVerdict ~= "" then
		out[#out + 1] = "Waylaid Supplies (" .. it.crateVerdict .. ")"
	end
	if type(it.darkmoonQuest) == "number" then
		out[#out + 1] = "Darkmoon Faire"
	end
	if it.routeNeeded == true then
		if type(it.routeProfession) == "string" and it.routeProfession ~= "" then
			out[#out + 1] = it.routeProfession .. " route"
		else
			out[#out + 1] = "profession route"
		end
	end
	return out
end

function IT.HoverLine(it)
	if type(it) ~= "table" then
		return nil
	end
	local parts = {}
	if it.never ~= true and type(it.upTo) == "number" and it.upTo > 0 then
		local label = "keep up to " .. tostring(it.upTo)
		local src = IT.FormatUpToParts(it.upToParts, false)
		if src ~= nil then
			label = label .. " (" .. src .. ")"
		end
		parts[#parts + 1] = label
	elseif it.never ~= true then
		local confirmed = IT.ConfirmedReasons(it)
		if #confirmed > 0 then
			parts[#parts + 1] = "keep (" .. table.concat(confirmed, ", ") .. ")"
		elseif it.questPredicted == true then
			parts[#parts + 1] = "possible quest (predicted)"
		end
	end
	if it.noDisenchant == true then
		parts[#parts + 1] = "cannot be disenchanted"
	end
	if it.staleQuest == true or it.finished == true then
		parts[#parts + 1] = "quest finished/outlevelled"
	end
	if type(it.heldMail) == "number" and it.heldMail > 0 then
		parts[#parts + 1] = tostring(it.heldMail) .. " in mail"
	end
	if #parts == 0 and type(it.tags) == "table" and #it.tags > 0 then
		local shown = {}
		local i = 1
		while i <= #it.tags and #shown < 2 do
			if type(it.tags[i]) == "string" and it.tags[i] ~= "" then
				shown[#shown + 1] = it.tags[i]
			end
			i = i + 1
		end
		if #shown > 0 then
			parts[#parts + 1] = table.concat(shown, ", ")
		end
	end
	if #parts == 0 then
		return nil
	end
	return "ItemTree: " .. table.concat(parts, "; ")
end

local JRN = {}

function JRN.NameFromLink(link)
	local raw = HuckIdentity.StoreValue(link)
	if type(raw) ~= "string" or raw == "" then
		return nil
	end
	local name = string.match(raw, "|h%[(.-)%]|h")
	if type(name) == "string" and name ~= "" then
		return name
	end
	return nil
end

function JRN.ItemNameFor(group, storedName)
	if type(group) ~= "table" then
		return nil
	end
	if type(group.links) == "table" and #group.links > 0 then
		local matched = nil
		local i = 1
		while i <= #group.links do
			local parsed = JRN.NameFromLink(group.links[i])
			if parsed == nil then
				if #group.links > 1 then
					return nil
				end
			elseif matched == nil then
				matched = parsed
			elseif matched ~= parsed then
				return nil
			end
			i = i + 1
		end
		if matched ~= nil then
			return matched
		end
	end
	local fromLink = JRN.NameFromLink(group.link)
	if fromLink ~= nil then
		return fromLink
	end
	if type(storedName) == "string" and storedName ~= "" then
		return storedName
	end
	if C_Item ~= nil and type(C_Item.GetItemInfo) == "function" and type(group.itemId) == "number" then
		local infoName = HuckIdentity.StoreValue(SafeCall(C_Item.GetItemInfo, group.itemId))
		if type(infoName) == "string" and infoName ~= "" then
			return infoName
		end
	end
	if C_Item ~= nil and type(C_Item.GetItemNameByID) == "function" and type(group.itemId) == "number" then
		local idName = HuckIdentity.StoreValue(SafeCall(C_Item.GetItemNameByID, group.itemId))
		if type(idName) == "string" and idName ~= "" then
			return idName
		end
	end
	return nil
end

function JRN.HistoryFor(group, storedName, opts)
	if HuckJournalator == nil or type(HuckJournalator.GetItemHistory) ~= "function" then
		return nil
	end
	local itemName = JRN.ItemNameFor(group, storedName)
	if type(itemName) ~= "string" or itemName == "" then
		return nil
	end
	return HuckJournalator.GetItemHistory(itemName, opts)
end

function JRN.RepeatedFailures(jrn)
	if type(jrn) ~= "table" then
		return false
	end
	if HuckJournalator ~= nil and type(HuckJournalator.HasRepeatedFailures) == "function" then
		return HuckJournalator.HasRepeatedFailures(jrn)
	end
	local succ = jrn.successCount
	local fails = jrn.failureCount
	if type(succ) ~= "number" or type(fails) ~= "number" or fails < 3 then
		return false
	end
	local rate = jrn.sellRate
	if type(rate) ~= "number" then
		return false
	end
	return rate < 0.25
end

function JRN.ApplyReasonsAndConfidence(jrn, bestKind, confidence, reasons)
	if type(jrn) ~= "table" then
		return confidence
	end
	local succ = jrn.successCount
	local fails = jrn.failureCount
	local haveCounts = type(succ) == "number" and type(fails) == "number"
	local total = haveCounts and (succ + fails) or 0
	if JRN.RepeatedFailures(jrn) then
		AddReason(reasons, "Journalator: " .. tostring(succ) .. "/" .. tostring(total) .. " sold (repeated AH failures)")
		if bestKind == "ah" and confidence == "high" then
			confidence = "medium"
		end
	elseif bestKind == "ah" and type(jrn.meanSold) == "number" then
		if haveCounts and total > 0 then
			AddReason(
				reasons,
				"Journalator: mean sold " .. CopperShort(jrn.meanSold) .. " (" .. tostring(succ) .. "/" .. tostring(total) .. " sold)"
			)
		else
			AddReason(reasons, "Journalator: mean sold " .. CopperShort(jrn.meanSold))
		end
	end
	return confidence
end

function JRN.HoverLine(jrn)
	if type(jrn) ~= "table" then
		return nil
	end
	local parts = {}
	if type(jrn.meanSold) == "number" then
		parts[#parts + 1] = "mean sold " .. CopperShort(jrn.meanSold)
	elseif type(jrn.lastSold) == "number" then
		parts[#parts + 1] = "last sold " .. CopperShort(jrn.lastSold)
	end
	local succ = jrn.successCount
	local fails = jrn.failureCount
	if type(succ) == "number" and type(fails) == "number" then
		local total = succ + fails
		if total > 0 then
			if JRN.RepeatedFailures(jrn) then
				parts[#parts + 1] = tostring(succ) .. "/" .. tostring(total) .. " sold (low sell rate)"
			else
				parts[#parts + 1] = tostring(succ) .. "/" .. tostring(total) .. " sold"
			end
		end
	end
	if #parts == 0 then
		if type(jrn.meanBought) == "number" then
			parts[#parts + 1] = "mean bought " .. CopperShort(jrn.meanBought)
		elseif type(jrn.lastBought) == "number" then
			parts[#parts + 1] = "last bought " .. CopperShort(jrn.lastBought)
		end
	end
	if #parts == 0 then
		return nil
	end
	return "Journalator: " .. table.concat(parts, "; ")
end

local function DisenchantGate(group, reasons)
	local classified = group.classified
	local deBlocked = classified and classified.reason or "ineligible"
	local yieldStatus = classified and classified.yieldStatus or "unavailable"
	local deCandidate = UsefulGear(group)
	if deCandidate ~= true then
		return nil, deBlocked, yieldStatus, false, false
	end
	if type(group.itemTree) == "table" and group.itemTree.noDisenchant == true then
		AddReason(reasons, "Cannot be disenchanted (ItemTree)")
		return nil, "no_disenchant", yieldStatus, true, false
	end
	local requiredSkill = group.requiredSkill
	if type(requiredSkill) ~= "number" then
		AddReason(reasons, "Need Enchanting skill is unknown — disenchant is hidden")
		return nil, "required_skill_unknown", yieldStatus, true, true
	end
	if type(group.enchantingSkill) ~= "number" or group.enchantingSkill < requiredSkill then
		AddReason(reasons, "Need Enchanting " .. tostring(requiredSkill) .. " — disenchant is hidden")
		return nil, "skill_gated", yieldStatus, true, true
	end
	if group.disenchantKnown ~= true then
		AddReason(reasons, "Disenchant is not known")
		return nil, "spell_unknown", yieldStatus, true, false
	end
	if yieldStatus ~= "validated" and yieldStatus ~= "likely" then
		if deBlocked == "version_mismatch" or deBlocked == "unsupported_client" or deBlocked == "unsupported_ruleset" then
			AddReason(reasons, "Disenchant table does not apply to this client")
			return nil, deBlocked, yieldStatus, true, false
		end
		AddReason(reasons, "Disenchant unavailable outside validated coverage")
		return nil, "disenchant_unavailable", yieldStatus, true, false
	end
	if type(group.deCopper) == "number" then
		return group.deCopper, nil, yieldStatus, true, false
	end
	AddReason(reasons, "Yield materials lack prices — not looked up beyond the 250-ID cap")
	return nil, group.deBlocked or "missing_material_price", yieldStatus, true, false
end

local function ForceKeep(group, reasons, failed, ready)
	local forceKeep = false
	if group.location == "gear" then
		forceKeep = true
		AddReason(reasons, "Equipped — keep unless you choose otherwise")
	end
	if group.quest == true or group.protected == true then
		forceKeep = true
		AddReason(reasons, "Quest or protected item")
	end
	if type(group.links) == "table" and #group.links > 1 then
		forceKeep = true
		AddReason(reasons, "Item variants differ — keep/review")
	end
	if group.recipe == true then
		forceKeep = true
		AddReason(reasons, "Recipes aren't valued here, so decide yourself")
	end
	if failed then
		forceKeep = true
		AddReason(reasons, "Item data failed to load — keep/review")
	elseif not ready then
		forceKeep = true
		AddReason(reasons, "Item data is still pending")
	end
	if group.upgradeStatus == "upgrade" then
		forceKeep = true
		AddReason(reasons, "Confirmed upgrade — keep")
	elseif group.upgradeStatus == "later" then
		forceKeep = true
		AddReason(reasons, "Upgrade once your level allows it — keep")
	elseif group.upgradeStatus == "ambiguous" then
		forceKeep = true
		AddReason(reasons, "Upgrade status is ambiguous — keep/review")
	elseif group.upgradeStatus == "unsupported" then
		forceKeep = true
		AddReason(reasons, "Upgrade check input is unsupported — keep/review")
	elseif group.upgradeStatus == "unavailable" then
		forceKeep = true
		AddReason(reasons, "Upgrade check is unavailable — keep/review")
	end
	if group.keepAll == true then
		forceKeep = true
		AddReason(reasons, "Marked keep")
	end
	if type(group.disposableCount) == "number" and group.disposableCount <= 0 then
		forceKeep = true
		if group.keepAll ~= true and group.upgradeStatus ~= "upgrade" then
			AddReason(reasons, "Reserved quantity — keep")
		end
	end
	local it = group.itemTree
	if type(it) == "table" then
		if it.staleQuest == true or it.finished == true then
			AddReason(reasons, "Quest use already finished or outlevelled (ItemTree)")
		end
		if it.never ~= true then
			if type(it.upTo) == "number" and it.upTo > 0 then
				if group.keepAll ~= true then
					AddReason(reasons, IT.UpToReason(it))
				end
			else
				local confirmed = IT.ConfirmedReasons(it)
				if #confirmed > 0 then
					forceKeep = true
					AddReason(reasons, "ItemTree: keep (" .. table.concat(confirmed, ", ") .. ")")
				elseif it.questPredicted == true then
					AddReason(reasons, "Possible quest item (ItemTree predicted)")
				end
			end
		end
	end
	if group.bound == nil then
		AddReason(reasons, "Unknown binding — cannot list on the AH")
	end
	return forceKeep
end

local function ApplySkillToAction(action, group, opts)
	local copper, why = SkillCopperFor(action.kind, group.enchantingSkill, group.enchantingSkillMax, opts)
	action.skillCopper = copper
	if why ~= nil and copper == 0 then
		action.skillBlocked = why
	end
	ScoreAction(action)
	return why
end

local function ScoreActions(vendorAction, ahAction, deAction, group, opts, reasons)
	local skillBlocked = ApplySkillToAction(vendorAction, group, opts)
	local whyAh = ApplySkillToAction(ahAction, group, opts)
	if skillBlocked == nil then
		skillBlocked = whyAh
	end
	local whyDe = ApplySkillToAction(deAction, group, opts)
	if skillBlocked == nil then
		skillBlocked = whyDe
	end
	if skillBlocked ~= nil then
		AddReason(reasons, "Skill-up credit unavailable — scoring copper alone")
	end
	return skillBlocked
end

local function AddAvailabilityReasons(group, reasons, vendorAction, ahAction)
	if group.priceState == "stale" then
		AddReason(reasons, "Price older than 7 days")
	elseif group.priceState == "cap_omitted" then
		AddReason(reasons, "Over 250 price cap — not looked up this scan")
	elseif group.priceState == "missing" and group.bound ~= true then
		AddReason(reasons, "No AH price")
	end
	if group.fromCache == true and group.location == "bank" then
		AddReason(reasons, "Bank is cached")
	end
	if group.bound == true then
		AddReason(reasons, "Soulbound — can't be sold on AH")
	end
	if ahAction.unavailableReason == "cut_unknown" or ahAction.unavailableReason == "deposit_unknown" then
		AddReason(reasons, "Auction cut or deposit is unknown — AH unavailable")
	elseif ahAction.unavailableReason == "below_listing_min" then
		AddReason(reasons, "AH listing net is below the minimum")
	elseif ahAction.unavailableReason == "unknown_age" then
		AddReason(reasons, "Auction quote age is unknown — AH unavailable")
	end
	if vendorAction.unavailableReason == "sell_value_unverified" then
		AddReason(reasons, "Vendor sell value is unverified")
	elseif vendorAction.unavailableReason == "sell_value_inaccessible" then
		AddReason(reasons, "Vendor sell value is inaccessible")
	elseif vendorAction.unavailableReason == "sell_value_zero" then
		AddReason(reasons, "Vendor sell value is zero")
	end
end

local function ConsiderAction(action, best, runner)
	if type(action) ~= "table" or action.available ~= true then
		return best, runner
	end
	if best == nil or BetterAction(action, best) then
		return action, best
	end
	if runner == nil or BetterAction(action, runner) then
		return best, action
	end
	return best, runner
end

local function PickWinner(vendorAction, ahAction, deAction, forceKeep)
	if forceKeep == true then
		return nil, nil
	end
	local best, runner = ConsiderAction(vendorAction, nil, nil)
	best, runner = ConsiderAction(ahAction, best, runner)
	best, runner = ConsiderAction(deAction, best, runner)
	return best, runner
end

local function SweepEligible(group, qty, forceKeep, bestKind, vendorAction, ahAction)
	if group.location ~= "bags" or type(qty) ~= "number" or qty <= 0 or forceKeep == true then
		return false
	end
	if vendorAction.available ~= true or bestKind ~= "vendor" then
		return false
	end
	if ahAction.available == true then
		return false
	end
	local why = ahAction.unavailableReason
	return why == "below_listing_min"
		or why == "cut_unknown"
		or why == "deposit_unknown"
		or why == "no_quote"
		or why == "stale"
		or why == "unknown_age"
		or why == "unknown_binding"
		or why == "soulbound"
end

local function WriteVerdict(
	group, reasons, opts, qty, forceKeep, best, runner,
	vendorAction, ahAction, deAction, deCopper, deBlocked, yieldStatus, deCandidate, skillBlocked
)
	local bestKind = "keep"
	local bestCopper = nil
	local bestScore = nil
	local effortSeconds = nil
	if type(best) == "table" then
		bestKind = best.kind
		bestCopper = best.netCopper
		bestScore = best.score
		effortSeconds = best.effortSeconds
	end
	local runnerKind = nil
	local runnerCopper = nil
	if type(runner) == "table" then
		runnerKind = runner.kind
		runnerCopper = runner.netCopper
	end
	local gearUnpriced = false
	if deCandidate and bestKind == "vendor" then
		local why = ahAction.unavailableReason
		local noQuote = ahAction.available ~= true and why ~= "below_listing_min" and why ~= "soulbound"
		local canDisenchant = group.disenchantKnown == true
			and deBlocked ~= "skill_gated"
			and deBlocked ~= "required_skill_unknown"
			and deBlocked ~= "no_disenchant"
		gearUnpriced = noQuote or (canDisenchant and deAction.available ~= true)
	end
	local confidence = "medium"
	if group.priceState == "stale" or group.priceState == "cap_omitted" or group.priceState == "unknown_age" then
		confidence = "low"
	elseif deCandidate and (deBlocked == "skill_gated" or deBlocked == "required_skill_unknown") then
		confidence = "low"
	elseif gearUnpriced then
		confidence = "low"
	elseif bestKind == "keep" then
		confidence = "low"
	elseif group.priceState == "fresh" or (bestKind == "vendor" and ahAction.available ~= true) then
		confidence = "high"
	end
	if gearUnpriced then
		if deBlocked == "no_disenchant" then
			AddReason(reasons, "Gear can be worth more at auction — check before vendoring")
		else
			AddReason(reasons, "Gear can be worth more at auction or disenchanted — check before vendoring")
		end
	end
	if yieldStatus == "likely" and deAction.available == true then
		AddReason(reasons, "Disenchant value is an estimate from the public vanilla table")
		if confidence == "high" and (bestKind == "disenchant" or runnerKind == "disenchant") then
			confidence = "medium"
		end
	end
	if bestKind == "disenchant" then
		AddReason(reasons, "DE beats AH and vendor")
	elseif bestKind == "ah" then
		AddReason(reasons, "AH beats vendor and DE")
	elseif bestKind == "vendor" then
		AddReason(reasons, "Vendor value only")
	elseif forceKeep ~= true then
		AddReason(reasons, "Keep/review — no available sale path")
	end
	confidence = JRN.ApplyReasonsAndConfidence(group.journalator, bestKind, confidence, reasons)
	group.verdict = bestKind
	group.reasons = reasons
	group.vendorCopper = vendorAction.netCopper
	group.ahCopper = ahAction.ahCopper
	if ahAction.available == true or type(ahAction.netCopper) == "number" then
		group.ahNetCopper = ahAction.netCopper
	else
		group.ahNetCopper = nil
	end
	if ahAction.unavailableReason == "cut_unknown" or ahAction.unavailableReason == "deposit_unknown" then
		group.ahNetCopper = nil
	end
	group.deCopper = deCopper
	group.deBlocked = deBlocked
	group.yieldStatus = yieldStatus
	group.bestCopper = bestCopper
	group.bestKind = bestKind
	group.runnerKind = runnerKind
	group.runnerCopper = runnerCopper
	group.confidence = confidence
	group.followCopper = nil
	if bestKind ~= "keep" and type(bestCopper) == "number" then
		group.followCopper = bestCopper
	end
	group.effortSeconds = effortSeconds
	group.score = bestScore
	group.skillCopper = 0
	if type(best) == "table" and type(best.skillCopper) == "number" then
		group.skillCopper = best.skillCopper
	end
	group.skillBlocked = skillBlocked
	group.listingMinCopper = ListingMinOf(opts)
	group.depositCopper = ahAction.depositCopper
	group.ahUnavailableReason = ahAction.unavailableReason
	group.vendorUnavailableReason = vendorAction.unavailableReason
	group.sweepEligible = SweepEligible(group, qty, forceKeep, bestKind, vendorAction, ahAction)
	group.actions = { vendor = vendorAction, ah = ahAction, disenchant = deAction }
end

local function Decide(group, opts)
	opts = opts or {}
	local reasons = {}
	local readiness, ready, failed = Readiness(group)
	group.readiness = readiness
	local forceKeep = ForceKeep(group, reasons, failed, ready)

	local qty = group.disposableCount
	if type(qty) ~= "number" then
		qty = group.count
	end
	local quote = group.quote or {}
	local vendorAction = BuildVendorAction(quote, qty, opts)
	local ahAction = BuildAuctionAction(quote, group, qty, opts)
	local deCopper, deBlocked, yieldStatus, deCandidate = DisenchantGate(group, reasons)
	if ahAction.available == true then
		local alternative = 0
		if vendorAction.available == true then
			alternative = vendorAction.netCopper or 0
		end
		local advantage = (ahAction.netCopper or 0) - alternative
		if advantage < ListingMinOf(opts) then
			ahAction.available = false
			ahAction.unavailableReason = "below_listing_min"
		end
	end
	local rate = opts.copperPerSecond
	vendorAction.copperPerSecond = rate
	ahAction.copperPerSecond = rate
	local deAction = {
		kind = "disenchant",
		effortSeconds = EffortSeconds("disenchant", opts, group.deMaterialsListed == true),
		skillCopper = 0,
		available = false,
		netCopper = deCopper,
		copperPerSecond = rate,
	}
	if type(deCopper) == "number" then
		deAction.available = true
	else
		deAction.unavailableReason = deBlocked
	end
	local skillBlocked = ScoreActions(vendorAction, ahAction, deAction, group, opts, reasons)
	AddAvailabilityReasons(group, reasons, vendorAction, ahAction)
	local best, runner = PickWinner(vendorAction, ahAction, deAction, forceKeep)
	WriteVerdict(group, reasons, opts, qty, forceKeep, best, runner, vendorAction, ahAction, deAction, deCopper, deBlocked, yieldStatus, deCandidate, skillBlocked)
end

local function CompareItems(a, b)
	local as = a.score
	local bs = b.score
	if type(as) == "number" and type(bs) == "number" and as ~= bs then
		return as > bs
	end
	if type(as) == "number" and type(bs) ~= "number" then
		return true
	end
	if type(as) ~= "number" and type(bs) == "number" then
		return false
	end
	local ac = a.bestCopper or -1
	local bc = b.bestCopper or -1
	if ac ~= bc then
		return ac > bc
	end
	if a.itemId ~= b.itemId then
		return a.itemId < b.itemId
	end
	local la = LOC_ORDER[a.location] or 9
	local lb = LOC_ORDER[b.location] or 9
	if la ~= lb then
		return la < lb
	end
	return (a.name or "") < (b.name or "")
end

local function PriceState(group, providerPresent)
	if providerPresent ~= true then
		return "provider_absent"
	end
	if group.queried ~= true then
		return "cap_omitted"
	end
	if type(group.unitPrice) ~= "number" then
		return "missing"
	end
	if type(group.age) ~= "number" then
		return "unknown_age"
	end
	if group.age >= STALE_DAYS then
		return "stale"
	end
	return "fresh"
end

local function FillQuote(group, priceMap, prices, now, snapshot, providerPresent, opts)
	group.name = ItemName(group.itemId, group.link, group.name)
	local row = priceMap[group.itemId]
	if type(row) == "table" then
		group.queried = true
		if type(row.unitPrice) == "number" then
			group.unitPrice = row.unitPrice
		end
		if type(row.age) == "number" then
			group.age = EffectiveAge(row.age, prices, now, snapshot)
		end
	else
		group.queried = false
	end
	group.quote = BuildQuote(group.itemId, row, prices, now, snapshot, opts)
	if type(group.quote.unitPrice) == "number" then
		group.unitPrice = group.quote.unitPrice
	end
	if type(group.quote.age) == "number" then
		group.age = group.quote.age
	end
	group.priceState = PriceState(group, providerPresent)
	if group.quote.auctionFromCache == true and (group.priceState == "fresh" or group.priceState == "stale" or group.priceState == "unknown_age") then
		group.priceFromCache = true
	end
end

local function QuoteMapFromPrices(priceMap, prices, now, snapshot, opts)
	local map = {}
	local itemId, row = next(priceMap)
	while itemId ~= nil do
		if type(itemId) == "number" then
			map[itemId] = BuildQuote(itemId, row, prices, now, snapshot, opts)
		end
		itemId, row = next(priceMap, itemId)
	end
	return map
end

local function PrefsFromCapture(snapshot)
	if HuckShots ~= nil and HuckShots.IsDemo() == true then
		if HuckCapture ~= nil and type(HuckCapture.DemoPrefs) == "function" then
			return HuckCapture.DemoPrefs()
		end
		return { keepItems = {}, reservedCounts = {}, listingMinCopper = 0 }
	end
	local character
	if type(snapshot) == "table" then
		character = snapshot.character
	end
	if HuckCapture == nil then
		return nil
	end
	local prefs = {}
	if type(HuckCapture.KeepMap) == "function" then
		prefs.keepItems = HuckCapture.KeepMap(character)
	end
	if type(HuckCapture.ReservedMap) == "function" then
		prefs.reservedCounts = HuckCapture.ReservedMap(character)
	end
	if type(HuckCapture.ListingMinCopper) == "function" then
		prefs.listingMinCopper = HuckCapture.ListingMinCopper(character)
		if type(prefs.listingMinCopper) ~= "number" or prefs.listingMinCopper <= 0 then
			prefs.listingMinCopper = DEFAULT_LISTING_MIN
		end
	end
	return prefs
end

local function ItemKeepAll(itemId, opts, prefs)
	if type(opts.keepItems) == "table" then
		if opts.keepItems[itemId] == true or opts.keepItems[tostring(itemId)] == true then
			return true
		end
	end
	if opts.keepAll == true then
		return true
	end
	if type(prefs) == "table" and type(prefs.keepItems) == "table" then
		if prefs.keepItems[itemId] == true or prefs.keepItems[tostring(itemId)] == true then
			return true
		end
	end
	return false
end

local function ItemReserved(itemId, opts, prefs)
	if type(opts.reserved) == "table" then
		local value = opts.reserved[itemId]
		if value == nil then
			value = opts.reserved[tostring(itemId)]
		end
		if type(value) == "number" and value > 0 then
			return value
		end
	end
	if type(prefs) == "table" and type(prefs.reservedCounts) == "table" then
		local value = prefs.reservedCounts[itemId]
		if value == nil then
			value = prefs.reservedCounts[tostring(itemId)]
		end
		if type(value) == "number" and value > 0 then
			return value
		end
	end
	return 0
end

local function AllocateReserves(groups, opts, prefs)
	local remaining = {}
	local bags = {}
	local bank = {}
	local i = 1
	while i <= #groups do
		local group = groups[i]
		group.itemTree = IT.ContextFor(group, opts)
		group.upgradeStatus = UpgradeStatus(group, opts)
		group.keepAll = ItemKeepAll(group.itemId, opts, prefs)
		if remaining[group.itemId] == nil then
			remaining[group.itemId] = ItemReserved(group.itemId, opts, prefs)
		end
		local upTo = IT.UpToTarget(group.itemTree)
		if type(upTo) == "number" and upTo > remaining[group.itemId] then
			remaining[group.itemId] = upTo
		end
		if group.location == "bags" then
			bags[#bags + 1] = group
		else
			bank[#bank + 1] = group
		end
		i = i + 1
	end
	local function apply(list)
		local n = 1
		while n <= #list do
			local group = list[n]
			if group.keepAll == true or group.upgradeStatus == "upgrade" then
				group.reservedCount = group.count
				group.disposableCount = 0
			else
				local left = remaining[group.itemId] or 0
				local take = left
				if take > group.count then
					take = group.count
				end
				group.reservedCount = take
				remaining[group.itemId] = left - take
				group.disposableCount = group.count - take
			end
			n = n + 1
		end
	end
	apply(bags)
	apply(bank)
end

local function OwnedCountsMap(rows)
	local map = {}
	if type(rows) ~= "table" then
		return map
	end
	local i = 1
	while i <= #rows do
		local row = rows[i]
		if type(row) == "table" and type(row.itemId) == "number" and type(row.count) == "number" then
			local counts = map[row.itemId]
			if type(counts) ~= "table" then
				counts = { bags = 0, bank = 0 }
				map[row.itemId] = counts
			end
			if row.location == "bags" then
				counts.bags = counts.bags + row.count
			elseif row.location == "bank" then
				counts.bank = counts.bank + row.count
			end
		end
		i = i + 1
	end
	return map
end

local function OwnedOf(owned, itemId)
	local bags = 0
	local bank = 0
	if type(owned) ~= "table" or type(itemId) ~= "number" then
		return bags, bank
	end
	local counts = owned[itemId]
	if type(counts) ~= "table" then
		return bags, bank
	end
	if type(counts.bags) == "number" then
		bags = counts.bags
	end
	if type(counts.bank) == "number" then
		bank = counts.bank
	end
	return bags, bank
end

local function HeldReserveTarget(item, owned)
	if type(item) ~= "table" or type(item.itemId) ~= "number" then
		return 0
	end
	local bags, bank = OwnedOf(owned, item.itemId)
	local reserved = item.reservedCount
	if type(reserved) == "number" and reserved > 0 then
		if item.location == "bank" then
			return bags
		end
		return 0
	end
	if item.location == "bank" then
		return bags + bank
	end
	if bags > 0 then
		return bags
	end
	local count = item.count
	if type(count) ~= "number" or count < 1 then
		return 1
	end
	return count
end

local function SweepFromItems(items)
	local sweep = {}
	if type(items) ~= "table" then
		return sweep
	end
	local i = 1
	while i <= #items do
		local row = items[i]
		if type(row) == "table" and row.sweepEligible == true then
			sweep[#sweep + 1] = row
		end
		i = i + 1
	end
	return sweep
end

local function ClassifyGroup(group, snapshot, override, enchantingSkill)
	local lib = TableLib()
	local meta = {
		quality = group.quality,
		itemLevel = group.itemLevel,
		classID = group.classID,
		bound = group.bound,
		ready = group.readiness ~= "pending" and group.failed ~= true,
		failed = group.failed == true,
		enchantingSkill = enchantingSkill,
	}
	if lib and type(lib.Classify) == "function" then
		local client
		local ruleset
		if type(snapshot) == "table" then
			client = snapshot.client
			if type(snapshot.client) == "table" then
				ruleset = snapshot.client.ruleset
			end
		end
		return lib.Classify(meta, override, client, ruleset)
	end
	return {
		eligibility = "blocked",
		reason = "ineligible",
		yieldStatus = "unavailable",
		yields = {},
	}
end

local function TableStatus(override)
	local lib = TableLib()
	if lib and type(lib.Describe) == "function" then
		local described = lib.Describe(override)
		if type(described) == "table" then
			local status = "unvalidated"
			if type(described.provenance) == "table" then
				if described.provenance.status == "validated" or described.provenance.status == "likely" then
					status = described.provenance.status
				end
			end
			return described.tableVersion or "1", status, described.yieldBandCount
		end
	end
	return "1", "unvalidated", 0
end

local function AdviceSourceLabel(snapshotPresent)
	if snapshotPresent ~= true then
		return "No snapshot yet"
	end
	if HuckShots ~= nil and HuckShots.IsDemo() == true then
		return "Using demo capture"
	end
	local selected
	if HuckCapture ~= nil and HuckCapture.Select ~= nil then
		selected = HuckCapture.Select()
	end
	if type(selected) == "table" and selected.adviceState == "pending" then
		return "Live refresh pending"
	end
	if type(selected) == "table" and selected.adviceState == "retained" then
		return "Using prior capture"
	end
	if type(selected) == "table" and selected.source == "live" then
		return "Using live capture"
	end
	return "Using last matching capture"
end

local function AnnotateOwnedGroup(
	group, priceMap, prices, now, snapshot, providerPresent, opts, quoteMap,
	enchantingSkill, enchantingMax, disenchantKnown, override
)
	local storedName = HuckIdentity.StoreValue(group.name)
	FillQuote(group, priceMap, prices, now, snapshot, providerPresent, opts)
	group.journalator = JRN.HistoryFor(group, storedName, opts)
	if type(group.quote) == "table" then
		quoteMap[group.itemId] = group.quote
	end
	local readiness, ready = Readiness(group)
	group.readiness = readiness
	group.enchantingSkill = enchantingSkill
	group.enchantingSkillMax = enchantingMax
	group.disenchantKnown = disenchantKnown
	group.classified = ClassifyGroup(group, snapshot, override, enchantingSkill)
	local capturedSkill = group.requiredSkill
	if type(capturedSkill) == "number" then
		group.requiredSkill = capturedSkill
	else
		group.requiredSkill = nil
	end
	local qty = group.disposableCount
	if type(qty) ~= "number" then
		qty = group.count
	end
	local usableYield = group.classified and (group.classified.yieldStatus == "validated" or group.classified.yieldStatus == "likely")
	local itemTreeNoDe = type(group.itemTree) == "table" and group.itemTree.noDisenchant == true
	if usableYield and ready and not itemTreeNoDe then
		local deCopper, deWhy, weakest, listed = ExpectedDisenchant(group.classified.yields, quoteMap, qty, opts)
		group.deCopper = deCopper
		group.deBlocked = deWhy
		group.deMaterialsListed = listed == true
		if type(weakest) == "table" then
			group.deQuoteAge = weakest.age
			group.deFromCache = weakest.auctionFromCache == true
		end
	end
	Decide(group, opts)
end

local function ExportRow(group)
	return {
		itemId = group.itemId,
		name = group.name,
		quality = group.quality,
		count = group.count,
		location = group.location,
		bound = group.bound,
		itemLevel = group.itemLevel,
		classID = group.classID,
		eligibility = group.classified and group.classified.eligibility,
		readiness = group.readiness,
		requiredSkill = group.requiredSkill,
		verdict = group.verdict,
		reasons = group.reasons,
		vendorCopper = group.vendorCopper,
		ahCopper = group.ahCopper,
		ahNetCopper = group.ahNetCopper,
		deCopper = group.deCopper,
		deBlocked = group.deBlocked,
		yieldStatus = group.yieldStatus,
		bestCopper = group.bestCopper,
		bestKind = group.bestKind,
		runnerKind = group.runnerKind,
		runnerCopper = group.runnerCopper,
		confidence = group.confidence,
		followCopper = group.followCopper,
		priceState = group.priceState,
		priceAgeDays = group.age,
		fromCache = group.fromCache == true,
		skillGated = group.deBlocked == "skill_gated",
		unitPrice = group.unitPrice,
		effortSeconds = group.effortSeconds,
		score = group.score,
		skillCopper = group.skillCopper,
		skillBlocked = group.skillBlocked,
		listingMinCopper = group.listingMinCopper,
		depositCopper = group.depositCopper,
		ahUnavailableReason = group.ahUnavailableReason,
		vendorUnavailableReason = group.vendorUnavailableReason,
		quest = group.quest == true,
		protected = group.protected == true,
		upgradeStatus = group.upgradeStatus,
		reservedCount = group.reservedCount,
		disposableCount = group.disposableCount,
		keepAll = group.keepAll == true,
		sweepEligible = group.sweepEligible == true,
		sellValueState = group.quote and group.quote.sellValueState,
		deQuoteAge = group.deQuoteAge,
		deFromCache = group.deFromCache == true,
		itemTree = group.itemTree,
		journalator = group.journalator,
	}
end

local function SummariseItems(items)
	local counts = { all = #items, disenchant = 0, ah = 0, vendor = 0, keep = 0 }
	local totals = { disenchantCopper = 0, ahCopper = 0, vendorCopper = 0, followCopper = 0 }
	local g = 1
	while g <= #items do
		local row = items[g]
		if row.verdict == "disenchant" then
			counts.disenchant = counts.disenchant + 1
			if type(row.followCopper) == "number" then
				totals.disenchantCopper = totals.disenchantCopper + row.followCopper
			end
		elseif row.verdict == "ah" then
			counts.ah = counts.ah + 1
			if type(row.followCopper) == "number" then
				totals.ahCopper = totals.ahCopper + row.followCopper
			end
		elseif row.verdict == "vendor" then
			counts.vendor = counts.vendor + 1
			if type(row.followCopper) == "number" then
				totals.vendorCopper = totals.vendorCopper + row.followCopper
			end
		else
			counts.keep = counts.keep + 1
		end
		if type(row.followCopper) == "number" then
			totals.followCopper = totals.followCopper + row.followCopper
		end
		g = g + 1
	end
	return counts, totals
end

local function CoverageAge(coverage, prices, now, snapshot)
	local priced = 0
	local cap = 250
	if type(coverage) == "table" then
		if type(coverage.priced) == "number" then
			priced = coverage.priced
		end
		if type(coverage.cap) == "number" then
			cap = coverage.cap
		end
	end
	local storedAge
	if type(prices) == "table" and type(prices.items) == "table" then
		local p = 1
		while p <= #prices.items do
			local row = prices.items[p]
			if type(row) == "table" and type(row.age) == "number" then
				if storedAge == nil or row.age < storedAge then
					storedAge = row.age
				end
			end
			p = p + 1
		end
	end
	local priceAge = EffectiveAge(storedAge, prices, now, snapshot)
	if type(priceAge) ~= "number" and type(prices) == "table" and type(prices.cachedServerTime) == "number" and type(now) == "number" then
		priceAge = (now - prices.cachedServerTime) / 86400
		if priceAge < 0 then
			priceAge = 0
		end
	end
	return priced, cap, priceAge
end

local function BuildAssumptions(opts, ahCut, tableVersion)
	local assumptions = "Estimates: vendor "
		.. tostring(EffortSeconds("vendor", opts))
		.. "s, auction "
		.. tostring(EffortSeconds("ah", opts))
		.. "s, disenchant "
		.. tostring(EffortSeconds("disenchant", opts))
		.. "s"
		.. " (+"
		.. tostring(EffortSeconds("disenchant", opts, true) - EffortSeconds("disenchant", opts))
		.. "s if materials are listed). Scores are estimates. "
	if type(ahCut) == "number" then
		assumptions = assumptions .. "AH cut " .. tostring(ahCut) .. "% with deposit deducted once per listing. "
	else
		assumptions = assumptions .. "Auction cut and deposit unknown, so AH stays unavailable. "
	end
	return assumptions
		.. "Vendor sell value uses a verified game read only. Auctionator merchant buy prices are not vendor proceeds. "
		.. "Disenchant yields from bundled table v"
		.. tostring(tableVersion)
		.. " (Forever, armour + weapons). AH prices from Auctionator, owned IDs always, extras capped at 250, "
		.. "stale = 7+ days. Skill-up credit needs rank-and-action evidence."
end

function Advice.Compute(snapshot, opts)
	opts = CopyInject(opts)
	Advice.computeCount = (Advice.computeCount or 0) + 1
	local now = opts.now
	if type(now) ~= "number" then
		now = HuckIdentity.StoreValue(SafeCall(GetServerTime))
	end
	local prices
	local coverage
	if type(snapshot) == "table" then
		prices = snapshot.prices
		coverage = snapshot.priceCoverage
	end
	local providerPresent = type(prices) == "table"
	local priceMap = PriceMap(prices)
	local prefs = PrefsFromCapture(snapshot)
	if opts.listingMinCopper == nil and type(prefs) == "table" and type(prefs.listingMinCopper) == "number" then
		opts.listingMinCopper = prefs.listingMinCopper
	end
	local override = opts.table
	if override == nil then
		override = Advice.tableOverride
	end
	local enchantingSkill, enchantingMax = EnchantingSkill(snapshot)
	if type(opts.enchantingSkill) == "number" then
		enchantingSkill = opts.enchantingSkill
	end
	if type(opts.enchantingSkillMax) == "number" then
		enchantingMax = opts.enchantingSkillMax
	end
	local disenchantKnown = DisenchantKnown()
	if opts.disenchantKnown ~= nil then
		disenchantKnown = opts.disenchantKnown == true
	end
	local tableVersion, tableStatus, yieldBandCount = TableStatus(override)
	local blockedReason
	if tableStatus ~= "validated" and tableStatus ~= "likely" then
		blockedReason = "yield_table_unvalidated"
	end
	local groups = CollectOwned(snapshot)
	AllocateReserves(groups, opts, prefs)
	local quoteMap = QuoteMapFromPrices(priceMap, prices, now, snapshot, opts)
	local items = {}
	local i = 1
	while i <= #groups do
		local group = groups[i]
		AnnotateOwnedGroup(group, priceMap, prices, now, snapshot, providerPresent, opts, quoteMap, enchantingSkill, enchantingMax, disenchantKnown, override)
		if ShownLocation(group.location) then
			items[#items + 1] = ExportRow(group)
		end
		i = i + 1
	end
	local ownedCounts = OwnedCountsMap(items)
	table.sort(items, CompareItems)
	local truncated = false
	if #items > MAX_ITEMS then
		truncated = true
		while #items > MAX_ITEMS do
			table.remove(items)
		end
	end
	local sweep = SweepFromItems(items)
	local counts, totals = SummariseItems(items)
	local priced, cap, priceAge = CoverageAge(coverage, prices, now, snapshot)
	local actionCount = counts.disenchant + counts.ah + counts.vendor
	local snapshotPresent = type(snapshot) == "table"
	local sourceLabel = AdviceSourceLabel(snapshotPresent)
	local ahCut = AH_CUT
	if type(opts.cutPercent) == "number" then
		ahCut = opts.cutPercent
	end
	local listingMin = ListingMinOf(opts)
	local assumptions = BuildAssumptions(opts, ahCut, tableVersion)
	local model = {
		schemaVersion = SCHEMA_VERSION,
		snapshotPresent = snapshotPresent,
		sourceLabel = sourceLabel,
		providerPresent = providerPresent,
		enchantingSkill = enchantingSkill,
		enchantingSkillMax = enchantingMax,
		disenchantKnown = disenchantKnown == true,
		tableVersion = tableVersion,
		tableStatus = tableStatus,
		yieldBandCount = yieldBandCount,
		blockedReason = blockedReason,
		ahCut = ahCut,
		staleAfterDays = STALE_DAYS,
		listingMinCopper = listingMin,
		counts = counts,
		totals = totals,
		actionCount = actionCount,
		items = items,
		sweep = sweep,
		truncated = truncated == true,
		priced = priced,
		cap = cap,
		priceAgeDays = priceAge,
		itemCount = #items,
		assumptions = assumptions,
	}
	Advice.lastModel = model
	Advice.lastExport = model
	Advice.ownedCounts = ownedCounts
	return model
end

function Advice.Export(snapshot, opts)
	if type(snapshot) ~= "table" then
		if type(HuckDB) == "table" then
			snapshot = HuckDB.latest
		end
	end
	local exportOpts = CopyInject(opts)
	if exportOpts.demo ~= true then
		exportOpts.forExport = true
	end
	if HuckItemTree ~= nil and type(HuckItemTree.RequestDataIfSafe) == "function" then
		HuckItemTree.RequestDataIfSafe(exportOpts)
	end
	local model = Advice.Compute(snapshot, exportOpts)
	local pricesCached = false
	if type(snapshot) == "table" and type(snapshot.prices) == "table" then
		pricesCached = snapshot.prices.fromCache == true
	end
	local items = {}
	local i = 1
	while i <= #model.items do
		local row = model.items[i]
		local exported = {
			itemId = row.itemId,
			name = row.name,
			quality = row.quality,
			count = row.count,
			location = row.location,
			bound = row.bound,
			itemLevel = row.itemLevel,
			classID = row.classID,
			eligibility = row.eligibility,
			readiness = row.readiness,
			requiredSkill = row.requiredSkill,
			verdict = row.verdict,
			reasons = row.reasons,
			vendorCopper = row.vendorCopper,
			ahNetCopper = row.ahNetCopper,
			deCopper = row.deCopper,
			deBlocked = row.deBlocked,
			yieldStatus = row.yieldStatus,
			bestCopper = row.bestCopper,
			bestKind = row.bestKind,
			runnerKind = row.runnerKind,
			runnerCopper = row.runnerCopper,
			confidence = row.confidence,
			followCopper = row.followCopper,
			priceState = row.priceState,
			skillGated = row.skillGated == true,
			fromCache = row.fromCache == true,
			effortSeconds = row.effortSeconds,
			score = row.score,
			skillCopper = row.skillCopper,
			skillBlocked = row.skillBlocked,
			listingMinCopper = row.listingMinCopper,
			depositCopper = row.depositCopper,
			ahUnavailableReason = row.ahUnavailableReason,
			vendorUnavailableReason = row.vendorUnavailableReason,
			upgradeStatus = row.upgradeStatus,
			reservedCount = row.reservedCount,
			disposableCount = row.disposableCount,
			sweepEligible = row.sweepEligible == true,
			sellValueState = row.sellValueState,
			unitPrice = row.unitPrice,
			itemTree = row.itemTree,
			journalator = row.journalator,
		}
		if type(row.priceAgeDays) == "number" then
			exported.priceAgeDays = row.priceAgeDays
		end
		if row.priceState == "fresh" or row.priceState == "stale" or row.priceState == "unknown_age" then
			exported.priceFromCache = pricesCached
		end
		items[i] = exported
		i = i + 1
	end
	local sweep = SweepFromItems(items)
	return {
		schemaVersion = SCHEMA_VERSION,
		providerPresent = model.providerPresent == true,
		enchantingSkill = model.enchantingSkill,
		disenchantKnown = model.disenchantKnown == true,
		tableVersion = model.tableVersion,
		tableStatus = model.tableStatus,
		blockedReason = model.blockedReason,
		ahCut = model.ahCut,
		staleAfterDays = model.staleAfterDays,
		listingMinCopper = model.listingMinCopper,
		counts = model.counts,
		totals = model.totals,
		actionCount = model.actionCount,
		truncated = model.truncated == true,
		assumptions = model.assumptions,
		items = items,
		sweep = sweep,
	}
end

local function LiveCharacter()
	return HuckIdentity.Live()
end

local function SameLivedCharacter(snapChar, live)
	return HuckIdentity.Same(snapChar, live)
end

local function PushSurfaces()
	Advice.Refresh()
	local isolated = HuckShots ~= nil and (HuckShots.IsDemo() == true or HuckShots.IsRunning() == true)
	if isolated ~= true and type(HuckCapture) == "table" and type(HuckCapture.view) == "table" then
		HuckCapture.view.advice = Advice.lastModel
	end
	if HuckOverview ~= nil and HuckOverview.Refresh ~= nil then
		HuckOverview.Refresh()
	end
end

local function CurrentSnapshot()
	if HuckCapture ~= nil and HuckCapture.Select ~= nil then
		return HuckCapture.Select().snapshot
	end
	if HuckShots ~= nil and HuckShots.IsDemo() == true then
		return HuckShots.ViewSnapshot()
	end
	if type(HuckDB) ~= "table" then
		return nil
	end
	local snapshot = HuckDB.latest
	if type(snapshot) == "table" and not SameLivedCharacter(snapshot.character, LiveCharacter()) then
		return nil
	end
	return snapshot
end

function Advice.EnsureModel()
	if type(Advice.lastModel) == "table" then
		return Advice.lastModel
	end
	local snapshot = CurrentSnapshot()
	if type(snapshot) ~= "table" then
		return nil
	end
	Advice.Compute(snapshot)
	return Advice.lastModel
end

function Advice.OnSelect()
	if Advice.SubscribeUpgrade ~= nil then
		Advice.SubscribeUpgrade()
	end
	if Advice.SubscribeItemTree ~= nil then
		Advice.SubscribeItemTree()
	end
	if HuckItemTree ~= nil and type(HuckItemTree.RequestDataIfSafe) == "function" then
		HuckItemTree.RequestDataIfSafe()
	end
	Advice.Compute(CurrentSnapshot())
	PushSurfaces()
end

function Advice.Recalculate()
	if HuckShots ~= nil and HuckShots.IsDemo() == true then
		Advice.Compute(HuckShots.ViewSnapshot())
		PushSurfaces()
		return
	end
	if Advice.SubscribeItemTree ~= nil then
		Advice.SubscribeItemTree()
	end
	if HuckItemTree ~= nil and type(HuckItemTree.RequestDataIfSafe) == "function" then
		HuckItemTree.RequestDataIfSafe()
	end
	if HuckCapture ~= nil and HuckCapture.Request ~= nil then
		HuckCapture.Request({ "all" }, { immediate = true })
	end
	Advice.Compute(CurrentSnapshot())
	PushSurfaces()
end

local function LocationOk(location, wanted)
	if wanted == "bags" then
		return location == "bags"
	end
	if wanted == "bank" then
		return location == "bank"
	end
	return ShownLocation(location)
end

local function VerdictOk(verdict, wanted)
	if wanted == "all" or wanted == nil then
		return true
	end
	return verdict == wanted
end

local function VisibleItems(model)
	local out = {}
	if type(model) ~= "table" or type(model.items) ~= "table" then
		return out
	end
	local i = 1
	while i <= #model.items do
		local row = model.items[i]
		if VerdictOk(row.verdict, Advice.verdictFilter) and LocationOk(row.location, Advice.location) then
			out[#out + 1] = row
		end
		i = i + 1
	end
	return out
end

local function Grouped(list, hideDe)
	local groups = {}
	local map = {}
	local i = 1
	while i <= #VERDICT_ORDER do
		local key = VERDICT_ORDER[i]
		map[key] = { verdict = key, items = {}, total = 0 }
		i = i + 1
	end
	local n = 1
	while n <= #list do
		local row = list[n]
		local bucket = map[row.verdict]
		if bucket == nil then
			bucket = map.keep
		end
		bucket.items[#bucket.items + 1] = row
		if type(row.followCopper) == "number" then
			bucket.total = bucket.total + row.followCopper
		end
		n = n + 1
	end
	local g = 1
	while g <= #VERDICT_ORDER do
		local key = VERDICT_ORDER[g]
		local bucket = map[key]
		if not (hideDe == true and key == "disenchant") and #bucket.items > 0 then
			groups[#groups + 1] = bucket
		end
		g = g + 1
	end
	return groups
end

local function Flatten(groups)
	local rows = {}
	local g = 1
	while g <= #groups do
		local bucket = groups[g]
		rows[#rows + 1] = { kind = "group", bucket = bucket }
		local i = 1
		while i <= #bucket.items do
			rows[#rows + 1] = { kind = "item", item = bucket.items[i] }
			i = i + 1
		end
		g = g + 1
	end
	return rows
end

local function VerdictLabel(verdict)
	if verdict == "disenchant" then
		return "Disenchant"
	end
	if verdict == "ah" then
		return "Sell on AH"
	end
	if verdict == "vendor" then
		return "Vendor"
	end
	return "Keep / review"
end

local function GroupTitle(verdict)
	if verdict == "disenchant" then
		return "DISENCHANT"
	end
	if verdict == "ah" then
		return "SELL ON AH"
	end
	if verdict == "vendor" then
		return "VENDOR"
	end
	return "KEEP / REVIEW"
end

local function NoteChipText(item)
	if type(item) ~= "table" then
		return nil
	end
	if item.priceState == "stale" then
		return "Stale price"
	end
	if item.priceState == "cap_omitted" then
		return "Over 250-price cap"
	end
	if item.priceState == "missing" and item.bound ~= true then
		return "No AH price"
	end
	if item.skillGated == true then
		if type(item.requiredSkill) == "number" then
			return "Need Enchanting " .. tostring(item.requiredSkill)
		end
		return "Need Enchanting"
	end
	if item.fromCache == true and item.location == "bank" then
		return "Bank cached"
	end
	return nil
end

local function VerdictColor(verdict)
	if verdict == "disenchant" then
		return DE_COL
	end
	if verdict == "ah" then
		return AH_COL
	end
	if verdict == "vendor" then
		return VENDOR_COL
	end
	return MUTED
end

local function KindLabel(kind)
	if kind == "disenchant" then
		return "DE"
	end
	if kind == "ah" then
		return "AH"
	end
	if kind == "vendor" then
		return "vendor"
	end
	return "keep"
end

local function BindLabel(bound)
	if bound == true then
		return "Soulbound"
	end
	if bound == false then
		return "BoE"
	end
	return "bind?"
end

local function LocLabel(location)
	if location == "bags" then
		return "Bags"
	end
	if location == "bank" then
		return "Bank"
	end
	if location == "gear" then
		return "Gear"
	end
	return "—"
end

local function ConfidenceLabel(confidence)
	if confidence == "high" then
		return "High"
	end
	if confidence == "low" then
		return "Low"
	end
	return "Medium"
end

local function ItemHoverLines(item)
	local lines = {}
	if type(item) ~= "table" then
		return lines
	end
	local meta = LocLabel(item.location) .. " ×" .. tostring(item.count or 1) .. "  " .. BindLabel(item.bound)
	if type(item.itemLevel) == "number" then
		meta = meta .. "  ilvl " .. tostring(item.itemLevel)
	end
	lines[#lines + 1] = meta
	if type(item.unitPrice) == "number" then
		lines[#lines + 1] = "AH " .. CopperShort(item.unitPrice) .. " each"
	elseif item.ahUnavailableReason ~= nil then
		lines[#lines + 1] = "AH unavailable"
	end
	if type(item.ahNetCopper) == "number" then
		lines[#lines + 1] = "AH net " .. CopperShort(item.ahNetCopper)
	end
	if type(item.vendorCopper) == "number" then
		lines[#lines + 1] = "Vendor " .. CopperShort(item.vendorCopper)
	elseif item.vendorUnavailableReason ~= nil then
		lines[#lines + 1] = "Vendor unavailable"
	end
	if type(item.deCopper) == "number" then
		lines[#lines + 1] = "Disenchant " .. CopperShort(item.deCopper)
	end
	if type(item.bestCopper) == "number" then
		lines[#lines + 1] = "Best " .. KindLabel(item.bestKind) .. " " .. CopperShort(item.bestCopper)
	end
	if type(item.priceAgeDays) == "number" then
		local age = FormatAge(item.priceAgeDays)
		if age ~= nil then
			lines[#lines + 1] = "Price age " .. age
		end
	end
	if type(item.reasons) == "table" then
		local i = 1
		while i <= #item.reasons do
			if type(item.reasons[i]) == "string" and item.reasons[i] ~= "" then
				lines[#lines + 1] = item.reasons[i]
			end
			i = i + 1
		end
	end
	local itLine = IT.HoverLine(item.itemTree)
	if type(itLine) == "string" and itLine ~= "" then
		lines[#lines + 1] = itLine
	end
	local jrnLine = JRN.HoverLine(item.journalator)
	if type(jrnLine) == "string" and jrnLine ~= "" then
		lines[#lines + 1] = jrnLine
	end
	return lines
end

local function QualityColor(quality)
	local rgb = QUALITY[quality]
	if type(rgb) == "table" then
		return rgb
	end
	return TEXT
end

local function HideRow(row)
	if row == nil then
		return
	end
	SetShown(row.frame, false)
	Theme.ClearHover(row.frame)
	row.frame.themeHoverBound = false
	if row.frame.SetScript then
		row.frame:SetScript("OnEnter", nil)
		row.frame:SetScript("OnLeave", nil)
	end
end

local function SetItemBits(row, on)
	if row.itemIcon then
		SetShown(row.itemIcon.frame, on)
	end
	SetShown(row.name, on)
	SetShown(row.meta, on)
	SetShown(row.chip, on)
	SetShown(row.compare, on)
	SetShown(row.confidence, on)
	if on ~= true then
		SetShown(row.noteChip, false)
	end
end

local function ItemSelectionKey(item)
	if type(item) ~= "table" then
		return nil
	end
	return tostring(item.location or "") .. ":" .. tostring(item.itemId or "") .. ":" .. tostring(item.bound == true)
end

local function SetGroupBits(row, on)
	SetShown(row.groupTitle, on)
	SetShown(row.groupCount, on)
	SetShown(row.groupTotalLabel, on)
end

local function PaintGroupRow(row, bucket)
	if bucket == nil then
		HideRow(row)
		return
	end
	SetShown(row.frame, true)
	row.boundItem = nil
	if row.frame.SetSelected then
		row.frame:SetSelected(false)
	end
	if row.frame.EnableMouse then
		row.frame:EnableMouse(false)
	end
	SetItemBits(row, false)
	SetGroupBits(row, true)
	Theme.ClearHover(row.frame)
	row.frame.themeHoverBound = false
	if row.frame.SetScript then
		row.frame:SetScript("OnEnter", nil)
		row.frame:SetScript("OnLeave", nil)
	end
	SetText(row.groupTitle, GroupTitle(bucket.verdict))
	SetColor(row.groupTitle, VerdictColor(bucket.verdict))
	SetText(row.groupCount, tostring(#bucket.items))
	SetColor(row.groupCount, MUTED)
	SetText(row.compare, "")
	SetShown(row.compare, false)
	SetText(row.confidence, "")
	SetShown(row.noteChip, false)
	if bucket.verdict == "keep" then
		SetShown(row.groupTotalLabel, true)
		SetText(row.groupTotalLabel, "not counted")
		PaintMoney(row.money, nil, { missing = "" })
		SetShown(row.money.prefix, false)
		SetShown(row.money.gold, false)
		SetShown(row.money.goldCoin, false)
		SetShown(row.money.silver, false)
		SetShown(row.money.silverCoin, false)
		SetShown(row.money.copperFs, false)
		SetShown(row.money.copperCoin, false)
	else
		SetText(row.groupTotalLabel, "")
		SetShown(row.groupTotalLabel, false)
		SetShown(row.money.prefix, true)
		SetShown(row.money.gold, true)
		SetShown(row.money.silver, true)
		SetShown(row.money.copperFs, true)
		PaintMoney(row.money, bucket.total, { rgb = TEXT })
	end
end

function Advice.CompareText(item)
	local compare = ""
	if type(item.runnerKind) == "string" then
		compare = "vs " .. KindLabel(item.runnerKind)
		if type(item.runnerCopper) == "number" then
			local g, s, c = SplitCopper(item.runnerCopper)
			if g ~= nil and g > 0 then
				compare = compare .. " " .. tostring(g) .. "g " .. string.format("%02d", s) .. "s"
			elseif g ~= nil and s > 0 then
				compare = compare .. " " .. tostring(s) .. "s " .. string.format("%02d", c) .. "c"
			elseif g ~= nil then
				compare = compare .. " " .. tostring(c) .. "c"
			end
		else
			compare = compare .. " n/a"
		end
	end
	if type(item.skillCopper) == "number" and item.skillCopper > 0 then
		if compare ~= "" then
			compare = compare .. "  "
		end
		compare = compare .. "skill-up +" .. tostring(Floor(item.skillCopper)) .. "c"
	end
	return compare
end

local function PaintInspector(views, item)
	if views == nil or views.inspectorCard == nil then
		return
	end
	local has = type(item) == "table"
	SetShown(views.inspectorBody, has)
	SetShown(views.inspectorEmpty, not has)
	if not has then
		views.inspectorItem = nil
		return
	end
	views.inspectorItem = item
	Theme.PaintItemIcon(views.inspectorIcon, item.itemId, item.quality)
	SetText(views.inspectorName, item.name or "Item")
	SetColor(views.inspectorName, QualityColor(item.quality))
	local meta = LocLabel(item.location) .. " x" .. tostring(item.count or 1) .. "  " .. BindLabel(item.bound)
	if type(item.itemLevel) == "number" then
		meta = meta .. "  ilvl " .. tostring(item.itemLevel)
	end
	if type(item.disposableCount) == "number" and item.disposableCount ~= item.count then
		meta = meta .. "  use " .. tostring(item.disposableCount)
	end
	SetText(views.inspectorMeta, meta)
	Theme.PaintVerdictBadge(views.inspectorVerdict, item.verdict, VerdictLabel(item.verdict))
	Theme.PaintConfidenceBadge(views.inspectorConf, item.confidence)

	local prov = {}
	if type(item.itemTree) == "table" then
		prov[#prov + 1] = "ItemTree"
	end
	if item.upgradeStatus == "upgrade" or item.upgradeStatus == "later" then
		prov[#prov + 1] = "BiS"
	end
	if type(item.journalator) == "table" then
		prov[#prov + 1] = "Journalator"
	end
	if #prov > 0 then
		Theme.PaintTag(views.inspectorProv, table.concat(prov, " + "), Theme.ACCENT, Theme.WELL)
		SetShown(views.inspectorProv, true)
	else
		SetShown(views.inspectorProv, false)
	end

	local function PaintRoute(slot, copper, unavailable, winner)
		if type(copper) == "number" then
			PaintMoney(slot.money, copper, { rgb = winner and Theme.POSITIVE or Theme.TEXT })
			SetText(slot.note, winner and "Best route" or "")
			SetColor(slot.note, winner and Theme.POSITIVE or Theme.MUTED)
		else
			PaintMoney(slot.money, nil, { missing = "—" })
			SetText(slot.note, unavailable or "Unavailable")
			SetColor(slot.note, Theme.MUTED)
		end
	end
	PaintRoute(views.routeDe, item.deCopper, item.deUnavailableReason and "Not eligible" or "Unavailable", item.verdict == "disenchant")
	PaintRoute(views.routeAh, item.ahNetCopper, item.ahUnavailableReason and "No quote / floor" or "Unavailable", item.verdict == "ah")
	PaintRoute(views.routeVendor, item.vendorCopper, item.vendorUnavailableReason and "Unsellable" or "Unavailable", item.verdict == "vendor")

	local noteLines = {}
	if type(item.reasons) == "table" then
		local r = 1
		while r <= #item.reasons and #noteLines < 3 do
			if type(item.reasons[r]) == "string" and item.reasons[r] ~= "" then
				noteLines[#noteLines + 1] = item.reasons[r]
			end
			r = r + 1
		end
	end
	local jLine = JRN.HoverLine(item.journalator)
	if type(jLine) == "string" and jLine ~= "" and #noteLines < 3 then
		noteLines[#noteLines + 1] = jLine
	end
	local itLine = IT.HoverLine(item.itemTree)
	if type(itLine) == "string" and itLine ~= "" and #noteLines < 3 then
		noteLines[#noteLines + 1] = itLine
	end
	if #noteLines == 0 then
		noteLines[1] = "Compare routes above before acting in game."
	end
	SetText(views.inspectorNotes, table.concat(noteLines, " "))

	if views.inspectorKeep ~= nil then
		local kept = item.keepAll == true
		views.inspectorKeep:SetButtonText(kept and "Kept (Release)" or "Keep Item")
		views.inspectorKeep:SetActive(kept)
	end
	if views.inspectorReserve ~= nil then
		local reserved = type(item.reservedCount) == "number" and item.reservedCount > 0
		views.inspectorReserve:SetButtonText(reserved and ("Reserved " .. tostring(item.reservedCount)) or "Reserve Stack")
		views.inspectorReserve:SetActive(reserved)
	end
end

local function SyncRowSelection(views)
	if views == nil or type(views.rows) ~= "table" then
		return
	end
	local i = 1
	while i <= #views.rows do
		local row = views.rows[i]
		if row ~= nil and row.frame ~= nil and row.frame.SetSelected then
			local match = row.boundItem ~= nil and ItemSelectionKey(row.boundItem) == Advice.selectedKey
			row.frame:SetSelected(match)
		end
		i = i + 1
	end
end

function Advice.SelectItem(item)
	Advice.selectedItem = item
	Advice.selectedKey = ItemSelectionKey(item)
	if Advice.views ~= nil then
		SyncRowSelection(Advice.views)
		PaintInspector(Advice.views, item)
	end
end

local function PaintItemRow(row, item)
	if item == nil then
		HideRow(row)
		return
	end
	SetShown(row.frame, true)
	if row.frame.EnableMouse then
		row.frame:EnableMouse(true)
	end
	SetGroupBits(row, false)
	SetItemBits(row, true)
	row.boundItem = item
	if row.frame.SetSelected then
		row.frame:SetSelected(ItemSelectionKey(item) == Advice.selectedKey)
	end
	local rgb = QualityColor(item.quality)
	if row.itemIcon then
		Theme.PaintItemIcon(row.itemIcon, item.itemId, item.quality)
		SetShown(row.itemIcon.frame, true)
	end
	SetText(row.name, item.name or "Item")
	SetColor(row.name, rgb)
	local meta = LocLabel(item.location) .. " x" .. tostring(item.count or 1) .. "  " .. BindLabel(item.bound)
	if type(item.itemLevel) == "number" then
		meta = meta .. "  ilvl " .. tostring(item.itemLevel)
	end
	if type(item.effortSeconds) == "number" then
		meta = meta .. "  ~" .. tostring(Floor(item.effortSeconds)) .. "s"
	end
	SetText(row.meta, meta)
	SetColor(row.meta, MUTED)
	local note = NoteChipText(item)
	if note == nil and item.sweepEligible == true then
		note = "Vendor sweep"
	end
	if note ~= nil then
		SetShown(row.noteChip, true)
		Theme.PaintTag(row.noteChip, note, Theme.TEXT_SECONDARY, Theme.WELL)
	else
		SetShown(row.noteChip, false)
	end
	Theme.Hover(row.frame, item.name or "Item", ItemHoverLines(item))
	Theme.PaintVerdictBadge(row.chip, item.verdict, VerdictLabel(item.verdict))
	SetShown(row.money.prefix, true)
	SetShown(row.money.gold, true)
	SetShown(row.money.silver, true)
	SetShown(row.money.copperFs, true)
	if type(item.bestCopper) == "number" then
		PaintMoney(row.money, item.bestCopper, { rgb = TEXT })
	else
		PaintMoney(row.money, nil, { missing = "—" })
	end
	local compare = Advice.CompareText(item)
	if compare ~= "" then
		SetText(row.compare, compare)
		SetColor(row.compare, MUTED)
		SetShown(row.compare, true)
	else
		SetText(row.compare, "")
		SetShown(row.compare, false)
	end
	SetText(row.confidence, ConfidenceLabel(item.confidence))
	if item.confidence == "high" then
		SetColor(row.confidence, GREEN)
	elseif item.confidence == "low" then
		SetColor(row.confidence, MUTED)
	else
		SetColor(row.confidence, Theme.INFO)
	end
	row.hasNote = note ~= nil
end

local function MakeCell(parent, x, w)
	local cell = CreateFrame("Frame", nil, parent)
	cell:SetPoint("TOPLEFT", parent, "TOPLEFT", x, 0)
	cell:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", x, 0)
	cell:SetWidth(w)
	return cell
end

local function SizeRow(row, h)
	row.frame:SetHeight(h)
	row.itemCell:SetHeight(h)
	row.verdictCell:SetHeight(h)
	row.valueCell:SetHeight(h)
	row.confCell:SetHeight(h)
end

local function EnsureRows(views, n)
	if views.rows == nil then
		views.rows = {}
	end
	if type(n) ~= "number" or n < 0 then
		n = 0
	end
	while #views.rows < n do
		local ri = #views.rows + 1
		local frame = Theme.ActionRow(views.scrollChild, GRID_W, ITEM_H, { alt = (ri % 2) == 0 })
		if frame.SetClipsChildren then
			frame:SetClipsChildren(true)
		end
		local row = { frame = frame }
		row.itemCell = MakeCell(frame, COL_ITEM, COL_ITEM_W)
		row.verdictCell = MakeCell(frame, COL_VERDICT, COL_VERDICT_W)
		row.valueCell = MakeCell(frame, COL_VALUE, COL_VALUE_W)
		row.confCell = MakeCell(frame, COL_CONF, COL_CONF_W)
		row.itemIcon = Theme.ItemIcon(row.itemCell, Theme.ICON_ADVICE)
		row.itemIcon.frame:SetPoint("TOPLEFT", row.itemCell, "TOPLEFT", 14, -8)
		row.icon = row.itemIcon.icon
		row.name = Theme.Text(row.itemCell, "body", 12, TEXT, NAME_MAX)
		row.name:SetPoint("TOPLEFT", row.itemCell, "TOPLEFT", ICON_TEXT_X, -8)
		row.meta = Theme.Text(row.itemCell, "body", 11, MUTED, NAME_MAX)
		row.meta:SetPoint("TOPLEFT", row.itemCell, "TOPLEFT", ICON_TEXT_X, -24)
		row.noteChip = Theme.Tag(row.itemCell, "", { height = 18, fontSize = 10 })
		row.noteChip:SetPoint("TOPLEFT", row.itemCell, "TOPLEFT", ICON_TEXT_X, -42)
		local groupMid = -math.floor(GROUP_H / 2)
		row.groupTitle = Theme.Label(row.itemCell, "title", 11, TEXT)
		row.groupTitle:SetPoint("LEFT", row.itemCell, "TOPLEFT", 8, groupMid)
		row.groupCount = Theme.Label(row.itemCell, "number", 11, MUTED)
		row.groupCount:SetPoint("LEFT", row.groupTitle, "RIGHT", 8, 0)
		row.chip = Theme.VerdictBadge(row.verdictCell, { width = CHIP_W, height = 22, fontSize = 11 })
		row.chip:SetPoint("LEFT", row.verdictCell, "LEFT", 0, 0)
		row.chipLabel = row.chip.label
		row.chipFill = row.chip.fill
		row.money = Theme.Money(row.valueCell, { size = 7, withCopper = true, fontSize = 12 })
		LayoutMoneyRight(row.money, row.valueCell, "TOPRIGHT", 0, -10)
		row.compare = Theme.Text(row.valueCell, "body", 11, MUTED, COL_VALUE_W)
		row.compare:SetPoint("TOPRIGHT", row.valueCell, "TOPRIGHT", 0, -28)
		if row.compare.SetJustifyH then
			row.compare:SetJustifyH("RIGHT")
		end
		row.groupTotalLabel = Theme.Label(row.valueCell, "body", 11, MUTED)
		row.groupTotalLabel:SetPoint("RIGHT", row.valueCell, "TOPRIGHT", 0, -math.floor(GROUP_H / 2))
		if row.groupTotalLabel.SetJustifyH then
			row.groupTotalLabel:SetJustifyH("RIGHT")
		end
		row.confidence = Theme.Label(row.confCell, "body", 11, TEXT)
		row.confidence:SetPoint("RIGHT", row.confCell, "RIGHT", -4, 0)
		if row.confidence.SetJustifyH then
			row.confidence:SetJustifyH("RIGHT")
		end
		if row.confidence.SetWidth then
			row.confidence:SetWidth(COL_CONF_W - 4)
		end
		frame:SetScript("OnClick", function()
			if type(row.boundItem) == "table" then
				Advice.SelectItem(row.boundItem)
			end
		end)
		views.rows[ri] = row
	end
end

local function CurrentViewH(views)
	if type(views) == "table" and type(views.viewH) == "number" then
		return views.viewH
	end
	return MAX_VIEW_H
end

local function LayoutFlat(views, flat)
	local y = 0
	local heights = {}
	local i = 1
	while i <= #views.rows do
		local spec = flat[i]
		local row = views.rows[i]
		if spec == nil then
			HideRow(row)
		else
			row.frame:ClearAllPoints()
			row.frame:SetPoint("TOPLEFT", views.scrollChild, "TOPLEFT", 0, -y)
			local h
			if spec.kind == "group" then
				h = GROUP_H
				SizeRow(row, h)
				PaintGroupRow(row, spec.bucket)
			else
				PaintItemRow(row, spec.item)
				h = ITEM_H
				if row.hasNote == true then
					h = ITEM_NOTE_H
				end
				SizeRow(row, h)
			end
			heights[#heights + 1] = h
			y = y + h
		end
		i = i + 1
	end
	return y, heights
end

local function ApplyViewH(views, viewH)
	if views == nil then
		return
	end
	if type(viewH) ~= "number" or viewH < 1 then
		viewH = MAX_VIEW_H
	end
	if viewH > MAX_VIEW_H then
		viewH = MAX_VIEW_H
	end
	views.viewH = viewH
	Advice.VIEW_H = viewH
	if views.scroll ~= nil and views.scroll.SetHeight then
		views.scroll:SetHeight(viewH)
	end
	if views.slider ~= nil and views.slider.SetHeight then
		views.slider:SetHeight(viewH)
	end
end

local function UpdateScroll(views, contentH)
	local viewH = CurrentViewH(views)
	if views.scrollChild ~= nil and views.scrollChild.SetHeight then
		local h = contentH
		if h < viewH then
			h = viewH
		end
		views.scrollChild:SetHeight(h)
	end
	local maxScroll = contentH - viewH
	if maxScroll < 0 then
		maxScroll = 0
	end
	local slider = views.slider
	if slider ~= nil and slider.SetMinMaxValues then
		slider:SetMinMaxValues(0, maxScroll)
	end
	local cur = ClampScroll(Advice.scrollOffset, 0, maxScroll)
	Advice.scrollOffset = cur
	if slider ~= nil and slider.SetValue then
		slider:SetValue(cur)
	end
	SetShown(slider, maxScroll > 0)
end

local function ResolveSelectedItem(visible)
	if type(visible) ~= "table" or #visible == 0 then
		Advice.selectedKey = nil
		Advice.selectedItem = nil
		return nil
	end
	if type(Advice.selectedKey) == "string" then
		local i = 1
		while i <= #visible do
			if ItemSelectionKey(visible[i]) == Advice.selectedKey then
				Advice.selectedItem = visible[i]
				return visible[i]
			end
			i = i + 1
		end
	end
	Advice.selectedItem = visible[1]
	Advice.selectedKey = ItemSelectionKey(visible[1])
	return visible[1]
end

local function PaintAdviceHeader(views, model, showEmpty)
	SetShown(views.statusRow, not showEmpty)
	SetShown(views.priceAgeChip, not showEmpty)
	SetShown(views.pricedChip, not showEmpty)
	SetShown(views.skillChip, not showEmpty)
	if model == nil or model.snapshotPresent ~= true then
		Theme.PaintStatusPill(views.priceAgeChip, "muted", "No snapshot yet")
		Theme.PaintStatusPill(views.pricedChip, "muted", "0 priced")
		Theme.PaintStatusPill(views.skillChip, "muted", "Enchanting —")
		SetText(views.source, "No snapshot yet")
	else
		if type(model.priceAgeDays) == "number" then
			local ageKind = model.priceAgeDays >= STALE_DAYS and "stale" or "live"
			Theme.PaintStatusPill(views.priceAgeChip, ageKind, "AH prices " .. (FormatAge(model.priceAgeDays) or "?") .. " ago")
		elseif model.providerPresent then
			Theme.PaintStatusPill(views.priceAgeChip, "cached", "AH prices, age unknown")
		else
			Theme.PaintStatusPill(views.priceAgeChip, "muted", "Auctionator not enabled")
		end
		Theme.PaintStatusPill(views.pricedChip, "live", tostring(model.priced) .. " / " .. tostring(model.cap) .. " priced")
		if type(model.enchantingSkill) == "number" then
			Theme.PaintStatusPill(views.skillChip, "cached", "Enchanting " .. tostring(model.enchantingSkill))
		else
			Theme.PaintStatusPill(views.skillChip, "muted", "Enchanting —")
		end
		SetText(views.source, model.sourceLabel or "Using last matching capture")
	end
	if views.statusRow ~= nil then
		views.statusRow:Layout()
	end
	if views.recalc ~= nil then
		views.recalc:SetButtonText("Rescan & Recalculate")
		if Advice.recalcArmed == true and views.recalc.edges ~= nil then
			Theme.PaintBorder(views.recalc.edges, Theme.POSITIVE)
		elseif views.recalc.Repaint ~= nil then
			views.recalc:Repaint()
		end
		Theme.Hover(views.recalc, "Rescan & Recalculate", {
			"Requests the shared live refresh.",
			"Does not snapshot or reload.",
			"Looks up Auctionator cache quotes. Does not scan or open the bank.",
		})
	end
end

function Advice.Refresh()
	if Advice.views == nil then
		return
	end
	local model = Advice.lastModel
	local views = Advice.views
	local showEmpty = Advice.forceEmpty == true
		or model == nil
		or (model.providerPresent ~= true and Advice.allowWithoutPrices ~= true)
	SetShown(views.empty, showEmpty)
	SetShown(views.tableCard, not showEmpty)
	SetShown(views.inspectorCard, not showEmpty)
	SetShown(views.follow, not showEmpty)
	if showEmpty then
		SetShown(views.slider, false)
	end
	PaintAdviceHeader(views, model, showEmpty)
	if model == nil then
		return
	end
	local hideDe = model.tableStatus ~= "validated" and model.tableStatus ~= "likely"
	views.verdictSeg:SetOptionLabel("all", "All " .. tostring(model.counts.all))
	views.verdictSeg:SetOptionLabel("disenchant", "Disenchant " .. tostring(model.counts.disenchant))
	views.verdictSeg:SetOptionLabel("ah", "Sell AH " .. tostring(model.counts.ah))
	views.verdictSeg:SetOptionLabel("vendor", "Vendor " .. tostring(model.counts.vendor))
	views.verdictSeg:SetOptionLabel("keep", "Keep " .. tostring(model.counts.keep))
	views.verdictSeg:SetOptionShown("disenchant", hideDe ~= true)
	views.verdictSeg:SetSelected(Advice.verdictFilter, true)
	views.locSeg:SetSelected(Advice.location, true)

	local visible = VisibleItems(model)
	local picked = ResolveSelectedItem(visible)
	local groups = Grouped(visible, hideDe)
	local flat = Flatten(groups)
	EnsureRows(views, #flat)
	local height, heights = LayoutFlat(views, flat)
	ApplyViewH(views, Theme.FitView(MAX_VIEW_H, heights))
	UpdateScroll(views, height)
	local filteredEmpty = (not showEmpty) and (#visible == 0)
	SetShown(views.filterEmpty, filteredEmpty)
	if showEmpty or filteredEmpty then
		SetShown(views.slider, false)
	end
	PaintInspector(views, picked)

	local follow = model.totals.followCopper
	SetText(views.followTitle, "If you follow all " .. tostring(model.actionCount) .. " actions")
	PaintMoney(views.followMoney, follow, { signed = true, rgb = GREEN, hideCopper = true })
	if views.followAh then
		SetText(views.followAh, "AH")
		PaintMoney(views.followAhMoney, model.totals.ahCopper, { rgb = MUTED, hideCopper = true })
	end
	if views.followVendor then
		SetText(views.followVendor, "Vendor")
		PaintMoney(views.followVendorMoney, model.totals.vendorCopper, { rgb = MUTED, hideCopper = true })
	end
	if views.followDeRow then
		SetShown(views.followDeRow, hideDe ~= true)
		if hideDe ~= true then
			SetText(views.followDe, "DE")
			PaintMoney(views.followDeMoney, model.totals.disenchantCopper, { rgb = MUTED, hideCopper = true })
		end
	end
	local sweepCount = type(model.sweep) == "table" and #model.sweep or 0
	if sweepCount > 0 then
		SetText(views.followNote, tostring(sweepCount) .. " bag stacks for a manual vendor sweep")
	else
		SetText(views.followNote, "")
	end
	SetText(views.assumptions, "")
	SetText(views.safe, "")
	local assumeLines = {
		"Keep rows are not counted.",
		"AH sales are not guaranteed.",
		model.assumptions,
	}
	if hideDe then
		assumeLines[#assumeLines + 1] = "Disenchant is unavailable until the bundled yield table is validated."
	end
	assumeLines[#assumeLines + 1] = "Advice only. Nothing is sold, posted or disenchanted for you."
	Theme.Hover(views.follow, "If you follow these actions", assumeLines)
end

function Advice.SetVerdict(verdict)
	if verdict ~= "disenchant" and verdict ~= "ah" and verdict ~= "vendor" and verdict ~= "keep" then
		verdict = "all"
	end
	Advice.verdictFilter = verdict
	Advice.scrollOffset = 0
	Advice.Refresh()
end

function Advice.SetLocation(location)
	if location ~= "bags" and location ~= "bank" then
		location = "both"
	end
	Advice.location = location
	Advice.scrollOffset = 0
	Advice.Refresh()
end

function Advice.SetForceEmpty(on)
	Advice.forceEmpty = on == true
	Advice.Refresh()
end

function Advice.ResetView()
	Advice.verdictFilter = "all"
	Advice.location = "both"
	Advice.allowWithoutPrices = false
	Advice.selectedKey = nil
	Advice.selectedItem = nil
	Advice.recalcArmed = false
	if HuckShots == nil or HuckShots.IsRunning() ~= true then
		Advice.forceEmpty = false
	end
	Advice.scrollOffset = 0
	if Advice.views ~= nil then
		Advice.Refresh()
	end
end

function Advice.PrintPriceHelp()
	pcall(print, "Install Auctionator, /reload, then run a scan at any auctioneer. Advice doesn't scan for you.")
end

function Advice.ShowWithoutPrices()
	Advice.allowWithoutPrices = true
	if Advice.lastModel == nil then
		Advice.Compute(CurrentSnapshot())
	end
	Advice.Refresh()
end

local function BuildInspector(parent, views)
	local card = Theme.Card(parent, 584, -TABLE_TOP, 356, 334)
	views.inspectorCard = card

	local body = CreateFrame("Frame", nil, card)
	body:SetPoint("TOPLEFT", card, "TOPLEFT", 0, 0)
	body:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", 0, 0)
	views.inspectorBody = body

	views.inspectorIcon = Theme.ItemIcon(body, 28)
	views.inspectorIcon.frame:SetPoint("TOPLEFT", body, "TOPLEFT", 12, -12)
	views.inspectorName = Theme.Text(body, "title", 13, TEXT, 290)
	views.inspectorName:SetPoint("TOPLEFT", body, "TOPLEFT", 48, -12)
	views.inspectorMeta = Theme.Text(body, "body", 11, MUTED, 290)
	views.inspectorMeta:SetPoint("TOPLEFT", body, "TOPLEFT", 48, -28)

	views.inspectorVerdict = Theme.VerdictBadge(body, { width = 80, height = 20, fontSize = 11 })
	views.inspectorVerdict:SetPoint("TOPLEFT", body, "TOPLEFT", 12, -50)
	views.inspectorConf = Theme.ConfidenceBadge(body, { width = 76, height = 20 })
	views.inspectorConf:SetPoint("LEFT", views.inspectorVerdict, "RIGHT", 6, 0)
	views.inspectorProv = Theme.Tag(body, "", { height = 20, fontSize = 10 })
	views.inspectorProv:SetPoint("LEFT", views.inspectorConf, "RIGHT", 6, 0)
	SetShown(views.inspectorProv, false)

	local routes = Theme.Well(body, 12, -78, 332, 92)
	local routesHead = Theme.Label(routes, "title", 10, Theme.ACCENT)
	routesHead:SetPoint("TOPLEFT", routes, "TOPLEFT", 10, -7)
	SetText(routesHead, "ROUTE COMPARISON")

	local function RouteRow(label, y)
		local r = CreateFrame("Frame", nil, routes)
		r:SetPoint("TOPLEFT", routes, "TOPLEFT", 10, y)
		r:SetSize(312, 20)
		local slot = { frame = r }
		slot.name = Theme.Label(r, "body", 11, TEXT)
		slot.name:SetPoint("LEFT", r, "LEFT", 0, 0)
		SetText(slot.name, label)
		slot.note = Theme.Text(r, "body", 11, MUTED, 124)
		slot.note:SetPoint("LEFT", r, "LEFT", 84, 0)
		slot.money = Theme.Money(r, { size = 8, fontSize = 11, withCopper = true })
		LayoutMoneyRight(slot.money, r, "RIGHT", 0, 0)
		return slot
	end
	views.routeDe = RouteRow("Disenchant", -24)
	views.routeAh = RouteRow("Sell on AH", -46)
	views.routeVendor = RouteRow("Vendor", -68)

	views.inspectorNotes = Theme.Text(body, "body", 11, Theme.TEXT_SECONDARY, 332, "wrap")
	views.inspectorNotes:SetPoint("TOPLEFT", body, "TOPLEFT", 12, -178)
	views.inspectorNotes:SetHeight(64)
	if views.inspectorNotes.SetMaxLines then
		views.inspectorNotes:SetMaxLines(4)
	end
	views.inspectorNotes.huckTruncates = true

	local function RecomputeAfterControl()
		Advice.Compute(CurrentSnapshot())
		PushSurfaces()
	end
	views.inspectorKeep = Theme.Button(body, "Keep Item", {
		variant = "secondary",
		width = 162,
		height = 28,
		fontSize = 11,
		tooltipTitle = "Keep Item",
		tooltipLines = {
			"Protect this item so Advice keeps it out of sell and disenchant lists.",
		},
		onClick = function()
			local item = views.inspectorItem
			if type(item) ~= "table" or type(item.itemId) ~= "number" then
				return
			end
			if HuckCapture ~= nil and HuckCapture.SetKeepItem ~= nil then
				HuckCapture.SetKeepItem(item.itemId, item.keepAll ~= true)
			end
			RecomputeAfterControl()
		end,
	})
	views.inspectorKeep:SetPoint("TOPLEFT", body, "TOPLEFT", 12, -256)

	views.inspectorReserve = Theme.Button(body, "Reserve Stack", {
		variant = "secondary",
		width = 162,
		height = 28,
		fontSize = 11,
		tooltipTitle = "Reserve Stack",
		tooltipLines = {
			"Hold a partial reserve of this item out of sell or disenchant suggestions.",
		},
		onClick = function()
			local item = views.inspectorItem
			if type(item) ~= "table" or type(item.itemId) ~= "number" then
				return
			end
			if HuckCapture == nil or HuckCapture.SetReservedCount == nil then
				return
			end
			HuckCapture.SetReservedCount(item.itemId, HeldReserveTarget(item, Advice.ownedCounts))
			RecomputeAfterControl()
		end,
	})
	views.inspectorReserve:SetPoint("TOPRIGHT", body, "TOPRIGHT", -12, -256)

	views.inspectorHint = Theme.Text(body, "body", 11, MUTED, 332)
	views.inspectorHint:SetPoint("TOPLEFT", body, "TOPLEFT", 12, -294)
	SetText(views.inspectorHint, "Protected items stay out of sell and DE suggestions.")

	views.inspectorEmpty = Theme.Text(card, "body", 12, MUTED, 300, "wrap")
	views.inspectorEmpty:SetPoint("CENTER", card, "CENTER", 0, 0)
	if views.inspectorEmpty.SetJustifyH then
		views.inspectorEmpty:SetJustifyH("CENTER")
	end
	SetText(views.inspectorEmpty, "Select an item on the left to inspect its routes and keep/reserve controls.")
	SetShown(views.inspectorEmpty, false)
end

function Advice.Build(parent)
	if parent == nil or Advice.views ~= nil then
		return Advice.views
	end
	local views = { root = parent, viewH = MAX_VIEW_H }

	views.verdictSeg = Theme.SegmentedControl(parent, {
		{ id = "all", label = "All 0" },
		{ id = "disenchant", label = "Disenchant 0", color = DE_COL },
		{ id = "ah", label = "Sell AH 0", color = AH_COL },
		{ id = "vendor", label = "Vendor 0", color = VENDOR_COL },
		{ id = "keep", label = "Keep 0" },
	}, {
		height = 26,
		selected = "all",
		onChange = function(id)
			Advice.SetVerdict(id)
		end,
	})
	views.verdictSeg:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, FILTER_Y)
	views.filterAll = views.verdictSeg.byId.all
	views.filterDe = views.verdictSeg.byId.disenchant
	views.filterAh = views.verdictSeg.byId.ah
	views.filterVendor = views.verdictSeg.byId.vendor
	views.filterKeep = views.verdictSeg.byId.keep

	views.recalc = Theme.Button(parent, "Rescan & Recalculate", {
		variant = "primary",
		width = 156,
		height = 26,
		fontSize = 11,
		onClick = function()
			Advice.recalcArmed = true
			views.recalc:SetButtonText("Refreshing...")
			Advice.Recalculate()
		end,
	})
	views.recalc:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -16, FILTER_Y)

	views.locSeg = Theme.SegmentedControl(parent, {
		{ id = "both", label = "All", width = 44 },
		{ id = "bags", label = "Bags", width = 50 },
		{ id = "bank", label = "Bank", width = 50 },
	}, {
		height = 26,
		selected = "both",
		onChange = function(id)
			Advice.SetLocation(id)
		end,
	})
	views.locSeg:SetPoint("RIGHT", views.recalc, "LEFT", -8, 0)
	views.locBoth = views.locSeg.byId.both
	views.locBags = views.locSeg.byId.bags
	views.locBank = views.locSeg.byId.bank

	local statusRow = Theme.Row(parent, 8)
	statusRow:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, -42)
	views.statusRow = statusRow
	views.priceAgeChip = statusRow:Add(Theme.StatusPill(parent, "AH prices"))
	views.priceAge = views.priceAgeChip.label
	views.pricedChip = statusRow:Add(Theme.StatusPill(parent, "0 / 250 priced"))
	views.priced = views.pricedChip.label
	views.skillChip = statusRow:Add(Theme.StatusPill(parent, "Enchanting —"))
	views.skill = views.skillChip.label
	statusRow:Layout()

	views.source = Theme.Label(parent, "body", 11, MUTED)
	views.source:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -16, -46)
	if views.source.SetJustifyH then
		views.source:SetJustifyH("RIGHT")
	end
	SetText(views.source, "No snapshot yet")

	-- Master List Card (Left Pane)
	local tableCardH = 426
	local tableCard = Theme.Card(parent, 16, -TABLE_TOP, TABLE_W, tableCardH)
	views.tableCard = tableCard
	local function Head(text, x, w, justify)
		local fs = Theme.Label(tableCard, "title", 10, MUTED)
		fs:SetPoint("TOPLEFT", tableCard, "TOPLEFT", TABLE_PAD + x, -8)
		if fs.SetWidth then
			fs:SetWidth(w)
		end
		if fs.SetJustifyH then
			fs:SetJustifyH(justify or "LEFT")
		end
		SetText(fs, text)
		return fs
	end
	views.headItem = Head("ITEM", COL_ITEM + 14, COL_ITEM_W - 14, "LEFT")
	views.headVerdict = Head("VERDICT", COL_VERDICT, COL_VERDICT_W, "LEFT")
	views.headBest = Head("BEST VALUE", COL_VALUE, COL_VALUE_W, "RIGHT")
	views.headConf = Head("CONF", COL_CONF, COL_CONF_W - 4, "RIGHT")

	local scroll = CreateFrame("ScrollFrame", nil, tableCard)
	scroll:SetPoint("TOPLEFT", tableCard, "TOPLEFT", TABLE_PAD, -HEAD_H)
	scroll:SetSize(GRID_W, MAX_VIEW_H)
	if scroll.EnableMouse then
		scroll:EnableMouse(true)
	end
	if scroll.EnableMouseWheel then
		scroll:EnableMouseWheel(true)
	end
	local child = CreateFrame("Frame", nil, scroll)
	child:SetSize(GRID_W, MAX_VIEW_H)
	scroll:SetScrollChild(child)
	views.scroll = scroll
	views.scrollChild = child
	local slider = Theme.ThinSlider(tableCard, MAX_VIEW_H, ITEM_H)
	slider:SetPoint("TOPRIGHT", tableCard, "TOPRIGHT", -6, -HEAD_H)
	views.slider = slider
	views.rows = {}
	EnsureRows(views, DETAIL_VIEW_ROWS)
	slider:SetScript("OnValueChanged", function(self, value)
		if type(value) ~= "number" and self.GetValue then
			value = self:GetValue()
		end
		local minV, maxV = 0, 0
		if self.GetMinMaxValues then
			minV, maxV = self:GetMinMaxValues()
		end
		value = ClampScroll(value, minV, maxV)
		Advice.scrollOffset = value
		if views.scroll ~= nil and views.scroll.SetVerticalScroll then
			views.scroll:SetVerticalScroll(value)
		end
	end)
	local function OnWheel(_, delta)
		if type(delta) ~= "number" then
			delta = 0
		end
		local minV, maxV = 0, 0
		if slider.GetMinMaxValues then
			minV, maxV = slider:GetMinMaxValues()
		end
		slider:SetValue(ClampScroll(Advice.scrollOffset - (delta * ITEM_H), minV, maxV))
	end
	scroll:SetScript("OnMouseWheel", OnWheel)

	-- Filtered-zero empty state inside Master List
	local filterEmpty = CreateFrame("Frame", nil, tableCard)
	filterEmpty:SetPoint("TOPLEFT", tableCard, "TOPLEFT", 24, -120)
	filterEmpty:SetSize(TABLE_W - 48, 120)
	local feTitle = Theme.Label(filterEmpty, "title", 13, TEXT)
	feTitle:SetPoint("TOP", filterEmpty, "TOP", 0, -10)
	if feTitle.SetJustifyH then
		feTitle:SetJustifyH("CENTER")
	end
	SetText(feTitle, "No items match the current filter")
	local feBtn = Theme.Button(filterEmpty, "Show All Items", {
		variant = "secondary",
		width = 128,
		height = 26,
		fontSize = 11,
		onClick = function()
			Advice.verdictFilter = "all"
			Advice.location = "both"
			Advice.Refresh()
		end,
	})
	feBtn:SetPoint("TOP", feTitle, "BOTTOM", 0, -14)
	views.filterEmpty = filterEmpty
	views.filterEmptyBtn = feBtn
	filterEmpty:Hide()

	-- Right Pane: Inspector + Follow Summary
	BuildInspector(parent, views)

	local follow = Theme.Card(parent, 584, -414, 356, FOLLOW_H)
	views.follow = follow
	views.followTitle = Theme.Text(follow, "title", 11, Theme.ACCENT, 210)
	views.followTitle:SetPoint("TOPLEFT", follow, "TOPLEFT", 12, -10)
	views.followMoney = Theme.Money(follow, { size = 10, withCopper = false, fontSize = 13 })
	LayoutMoneyRight(views.followMoney, follow, "TOPRIGHT", -12, -16)

	views.followDeRow = CreateFrame("Frame", nil, follow)
	views.followDeRow:SetPoint("TOPLEFT", follow, "TOPLEFT", 12, -36)
	views.followDeRow:SetSize(96, 18)
	views.followDe = Theme.Label(views.followDeRow, "body", 11, DE_COL)
	views.followDe:SetPoint("LEFT", views.followDeRow, "LEFT", 0, 0)
	views.followDeMoney = Theme.Money(views.followDeRow, { size = 6, withCopper = false, fontSize = 11 })
	Theme.PlaceMoney(views.followDeMoney, views.followDe, "RIGHT", 4, 0)

	views.followAh = Theme.Label(follow, "body", 11, AH_COL)
	views.followAh:SetPoint("TOPLEFT", follow, "TOPLEFT", 118, -36)
	views.followAhMoney = Theme.Money(follow, { size = 6, withCopper = false, fontSize = 11 })
	Theme.PlaceMoney(views.followAhMoney, views.followAh, "RIGHT", 4, 0)

	views.followVendor = Theme.Label(follow, "body", 11, VENDOR_COL)
	views.followVendor:SetPoint("TOPLEFT", follow, "TOPLEFT", 224, -36)
	views.followVendorMoney = Theme.Money(follow, { size = 6, withCopper = false, fontSize = 11 })
	Theme.PlaceMoney(views.followVendorMoney, views.followVendor, "RIGHT", 4, 0)

	views.followNote = Theme.Text(follow, "body", 11, MUTED, 332)
	views.followNote:SetPoint("TOPLEFT", follow, "TOPLEFT", 12, -60)
	views.assumptions = Theme.Label(follow, "body", 11, MUTED)
	views.assumptions:SetPoint("TOPLEFT", follow, "TOPLEFT", 12, -60)
	SetText(views.assumptions, "")
	SetShown(views.assumptions, false)
	views.safe = Theme.Label(follow, "body", 11, MUTED)
	views.safe:SetPoint("TOPLEFT", follow, "TOPLEFT", 12, -60)
	SetText(views.safe, "")
	SetShown(views.safe, false)

	-- No-Prices Empty Overlay
	local empty = Theme.Card(parent, 16, -TABLE_TOP, 924, 426)
	if empty.SetFrameLevel and parent.GetFrameLevel then
		empty:SetFrameLevel((parent:GetFrameLevel() or 0) + 8)
	end
	local emptyRing = Theme.EmptyRing(empty, 48)
	emptyRing:SetPoint("CENTER", empty, "CENTER", 0, 74)
	views.emptyRing = emptyRing
	views.emptyCoin = emptyRing.coin
	views.emptyTitle = Theme.Label(empty, "title", 16, TEXT)
	views.emptyTitle:SetPoint("CENTER", empty, "CENTER", 0, 26)
	if views.emptyTitle.SetJustifyH then
		views.emptyTitle:SetJustifyH("CENTER")
	end
	SetText(views.emptyTitle, "No auction prices yet")
	views.emptyBody = Theme.Text(empty, "body", 12, MUTED, 420, "wrap")
	views.emptyBody:SetPoint("CENTER", empty, "CENTER", 0, -4)
	if views.emptyBody.SetJustifyH then
		views.emptyBody:SetJustifyH("CENTER")
	end
	SetText(views.emptyBody, "Auctionator is not installed or enabled. Scan at an auctioneer to unlock AH comparisons.")
	views.emptyShow = Theme.Button(empty, "Show vendor / DE / keep advice", {
		variant = "primary",
		width = 224,
		height = 30,
		fontSize = 11,
		onClick = function()
			Advice.ShowWithoutPrices()
		end,
	})
	views.emptyShow:SetPoint("CENTER", empty, "CENTER", -76, -54)
	views.emptyHelp = Theme.Button(empty, "How to add prices", {
		variant = "secondary",
		width = 136,
		height = 30,
		fontSize = 11,
		onClick = function()
			Advice.PrintPriceHelp()
		end,
	})
	views.emptyHelp:SetPoint("LEFT", views.emptyShow, "RIGHT", 10, 0)
	views.emptyNote = Theme.Label(empty, "body", 11, MUTED)
	views.emptyNote:SetPoint("CENTER", empty, "CENTER", 0, -96)
	SetText(views.emptyNote, "")
	Theme.Hover(empty, "No auction prices yet", {
		"Auctionator is not installed or enabled.",
		"Install Auctionator, /reload, then scan at an auctioneer.",
		"Advice does not scan for you.",
	})
	views.empty = empty
	empty:Hide()

	Advice.views = views
	return views
end

local function SubscribeUpgrade()
	if Advice.upgradeWatch == true then
		return
	end
	local api = ForeverLevelingBiS_API
	if type(api) ~= "table" then
		return
	end
	local function retry()
		if Advice.lastModel ~= nil then
			Advice.Compute(CurrentSnapshot())
			PushSurfaces()
		end
	end
	local changed = api.OnChanged
	if type(changed) == "table" then
		if type(changed.RegisterCallback) == "function" then
			local ok = pcall(changed.RegisterCallback, changed, "Huck", retry)
			if ok then
				Advice.upgradeWatch = true
			end
		elseif type(changed.Subscribe) == "function" then
			local ok = pcall(changed.Subscribe, changed, retry)
			if ok then
				Advice.upgradeWatch = true
			end
		end
	elseif type(changed) == "function" then
		local ok = pcall(changed, retry)
		if ok then
			Advice.upgradeWatch = true
		end
	end
end

function Advice.InjectQuotes(inject)
	if type(inject) == "table" then
		Advice.inject = inject
	else
		Advice.inject = nil
	end
end

function Advice.ClearInject()
	Advice.inject = nil
end

Advice.SCHEMA_VERSION = SCHEMA_VERSION
Advice.STALE_DAYS = STALE_DAYS
Advice.AH_CUT = AH_CUT
Advice.MAX_ITEMS = MAX_ITEMS
Advice.EFFORT_VENDOR = EFFORT_VENDOR
Advice.EFFORT_AH = EFFORT_AH
Advice.EFFORT_DISENCHANT = EFFORT_DISENCHANT
Advice.EFFORT_MATERIAL_LISTING = EFFORT_MATERIAL_LISTING
Advice.ITEM_H = ITEM_H
Advice.ITEM_NOTE_H = ITEM_NOTE_H
Advice.GROUP_H = GROUP_H
Advice.MAX_VIEW_H = MAX_VIEW_H
Advice.VIEW_H = MAX_VIEW_H
Advice.TABLE_TOP = TABLE_TOP
Advice.FILTER_Y = FILTER_Y
Advice.FOLLOW_H = FOLLOW_H
Advice.GRID = {
	width = GRID_W,
	tableW = TABLE_W,
	tablePad = TABLE_PAD,
	sliderW = Theme.SLIDER_W,
	item = COL_ITEM,
	itemW = COL_ITEM_W,
	verdict = COL_VERDICT,
	verdictW = COL_VERDICT_W,
	value = COL_VALUE,
	valueW = COL_VALUE_W,
	conf = COL_CONF,
	confW = COL_CONF_W,
}
function IT.OnChange()
	if HuckShots ~= nil and (HuckShots.IsDemo() == true or HuckShots.IsRunning() == true) then
		return
	end
	if Advice.lastModel ~= nil then
		Advice.Compute(CurrentSnapshot())
		PushSurfaces()
	end
end

function Advice.SubscribeItemTree()
	if HuckItemTree == nil or type(HuckItemTree.Subscribe) ~= "function" then
		return false
	end
	return HuckItemTree.Subscribe(IT.OnChange)
end

Advice.Decide = Decide
Advice.ExpectedDisenchant = ExpectedDisenchant
Advice.AhNet = AhNet
Advice.ListingNet = ListingNet
Advice.HeldReserveTarget = HeldReserveTarget
Advice.ItemHoverLines = ItemHoverLines
Advice.SubscribeUpgrade = SubscribeUpgrade

HuckAdvice = Advice
