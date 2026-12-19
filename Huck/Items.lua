local STALE_DAYS = 7
local MAX_TOP = 9
local MAX_SIDE = 4
local ROW_H = 36
local VIEW_H = ROW_H * MAX_TOP
local TABLE_W = 592
local TABLE_PAD = 12
local GRID_W = 554
local COL_ITEM = 0
local COL_ITEM_W = 192
local COL_QTY = 192
local COL_QTY_W = 36
local COL_WHERE = 232
local COL_WHERE_W = 54
local COL_UNIT = 290
local COL_UNIT_W = 86
local COL_STACK = 380
local COL_STACK_W = 98
local COL_AGE = 482
local COL_AGE_W = 72
local SIDE_ROW_H = 30
local SIDE_VIEW_H = MAX_SIDE * SIDE_ROW_H
local SIDE_CARD_H = 224
local NAME_GAP = 8

local Items = {
	location = "all",
	binding = "unbound",
	filterText = "",
	showAllUnpriced = false,
	lastModel = nil,
	views = nil,
}

local Theme = HuckTheme
local GOLD = Theme.ACCENT
local TEXT = Theme.TEXT
local MUTED = Theme.MUTED
local RED = Theme.NEGATIVE
local QUALITY = Theme.QUALITY
local LOC_ORDER = { bags = 1, bank = 2, gear = 3 }
local LOC_LABEL = { bags = "Bags", bank = "Bank", gear = "Gear" }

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

local function PaintMoney(row, copper)
	Theme.PaintMoney(row, copper, { missing = "—", hideCopper = true })
end

local function MakeMoney(parent, font, coinSize)
	return Theme.Money(parent, { size = coinSize or 8, withCopper = false, fontSize = 11 })
end

local function Card(parent, x, y, w, h)
	return Theme.Card(parent, x, y, w, h)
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

local function ItemName(itemId, fallbackLink, stored)
	if type(stored) == "string" and stored ~= "" then
		return stored
	end
	if type(GetItemInfo) == "function" then
		local name = HuckIdentity.StoreValue(SafeCall(GetItemInfo, itemId))
		if type(name) == "string" and name ~= "" then
			return name
		end
		if type(fallbackLink) == "string" then
			name = HuckIdentity.StoreValue(SafeCall(GetItemInfo, fallbackLink))
			if type(name) == "string" and name ~= "" then
				return name
			end
		end
	end
	if C_Item ~= nil and type(C_Item.GetItemNameByID) == "function" and type(itemId) == "number" then
		local name = HuckIdentity.StoreValue(SafeCall(C_Item.GetItemNameByID, itemId))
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

local function ItemQuality(item)
	if type(item) == "table" and type(item.quality) == "number" then
		return item.quality
	end
	if type(item) == "table" and type(item.itemId) == "number" and type(GetItemInfo) == "function" then
		local _, _, quality = SafeCall(GetItemInfo, item.itemId)
		quality = HuckIdentity.StoreValue(quality)
		if type(quality) == "number" then
			return quality
		end
	end
	return 1
end

local function QualityColor(quality)
	local rgb = QUALITY[quality]
	if type(rgb) == "table" then
		return rgb
	end
	return TEXT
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
			return "0d"
		end
		return tostring(hours) .. "h"
	end
	return tostring(math.floor(age + 0.5)) .. "d"
end

local function MatchesFilter(name, filter)
	if type(filter) ~= "string" or filter == "" then
		return true
	end
	if type(name) ~= "string" then
		return false
	end
	return string.find(string.lower(name), string.lower(filter), 1, true) ~= nil
end

local function LocationOk(location, wanted)
	if wanted == "all" or wanted == nil then
		return true
	end
	return location == wanted
end

local function BindingOk(bound, wanted)
	if wanted == "both" then
		return true
	end
	if wanted == "soulbound" then
		return bound == true
	end
	if wanted == "unbound" then
		return bound == false
	end
	return true
end

local function UnpricedReason(providerPresent, queried, unitPrice, vendorPrice)
	if providerPresent ~= true then
		return "provider_absent"
	end
	if queried ~= true then
		return "cap_omitted"
	end
	if type(unitPrice) ~= "number" and type(vendorPrice) ~= "number" then
		return "queried_no_price"
	end
	if type(unitPrice) ~= "number" then
		return "no_quote"
	end
	return nil
end

local function ReasonLabel(reason)
	if reason == "provider_absent" then
		return "provider off"
	end
	if reason == "cap_omitted" then
		return "lookup cap (250)"
	end
	if reason == "queried_no_price" then
		return "queried, no price"
	end
	if reason == "no_quote" then
		return "no AH quote"
	end
	return ""
end

local function AddOwned(groups, item, location)
	if type(item) ~= "table" or type(item.itemId) ~= "number" then
		return
	end
	local bound = BindState(item, location)
	local key = tostring(item.itemId) .. "\0" .. location .. "\0" .. BindKey(bound)
	local group = groups[key]
	local qty = item.count
	if type(qty) ~= "number" or qty <= 0 then
		qty = 1
	end
	if location == "gear" then
		qty = 1
	end
	if group == nil then
		group = {
			itemId = item.itemId,
			name = item.name,
			location = location,
			bound = bound,
			count = 0,
			quality = ItemQuality(item),
			link = item.link,
		}
		groups[key] = group
		groups[#groups + 1] = group
	end
	group.count = group.count + qty
	if type(group.quality) ~= "number" then
		group.quality = ItemQuality(item)
	end
end

local function CompareGroups(a, b)
	if a.stackValue ~= b.stackValue then
		return a.stackValue > b.stackValue
	end
	if a.itemId ~= b.itemId then
		return a.itemId < b.itemId
	end
	local la = LOC_ORDER[a.location] or 9
	local lb = LOC_ORDER[b.location] or 9
	if la ~= lb then
		return la < lb
	end
	local ba = BindKey(a.bound)
	local bb = BindKey(b.bound)
	if ba ~= bb then
		return ba < bb
	end
	return (a.name or "") < (b.name or "")
end

local function SortCopy(list)
	local out = {}
	local i = 1
	while i <= #list do
		out[i] = list[i]
		i = i + 1
	end
	table.sort(out, CompareGroups)
	return out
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
		local i = 1
		while i <= #section.items do
			AddOwned(groups, section.items[i], location)
			i = i + 1
		end
	end
	walk(snapshot.bags, "bags")
	walk(snapshot.bank, "bank")
	if type(snapshot.equipment) == "table" then
		local i = 1
		while i <= #snapshot.equipment do
			AddOwned(groups, snapshot.equipment[i], "gear")
			i = i + 1
		end
	end
	return groups
end

local function FillQuote(group, priceMap, prices, now, snapshot)
	group.name = ItemName(group.itemId, group.link, group.name)
	local row = priceMap[group.itemId]
	local unitPrice
	local vendorPrice
	local storedAge
	local queried = false
	local liveAge = false
	if type(row) == "table" then
		queried = true
		if type(row.unitPrice) == "number" then
			unitPrice = row.unitPrice
		end
		if type(row.vendorPrice) == "number" then
			vendorPrice = row.vendorPrice
		end
		if type(row.age) == "number" then
			storedAge = row.age
		end
	end
	if (HuckShots == nil or HuckShots.IsDemo() ~= true) and HuckCapture ~= nil and type(HuckCapture.QuoteItem) == "function" then
		local live = HuckCapture.QuoteItem(group.itemId, group.link)
		if type(live) == "table" then
			queried = true
			if type(live.unitPrice) == "number" then
				unitPrice = live.unitPrice
			end
			if type(live.vendorPrice) == "number" then
				vendorPrice = live.vendorPrice
			end
			if type(live.age) == "number" then
				storedAge = live.age
				liveAge = true
			end
		end
	end
	group.unitPrice = unitPrice
	group.vendorPrice = vendorPrice
	if liveAge then
		group.age = storedAge
	else
		group.age = EffectiveAge(storedAge, prices, now, snapshot)
	end
	group.queried = queried
	local policyUnit = 0
	local priced = false
	if group.bound == true then
		if type(vendorPrice) == "number" then
			policyUnit = vendorPrice
			priced = true
		end
	elseif type(unitPrice) == "number" then
		policyUnit = unitPrice
		priced = true
	elseif type(vendorPrice) == "number" then
		policyUnit = vendorPrice
		priced = true
		group.vendorFallback = true
	end
	group.policyUnit = policyUnit
	group.priced = priced
end

local function SetStackValue(group, binding, unitPrice, vendorPrice, policyUnit)
	if binding == "soulbound" then
		group.displayUnit = vendorPrice
		group.stackValue = (type(vendorPrice) == "number" and vendorPrice or 0) * group.count
		return
	end
	if binding == "both" then
		group.displayUnit = policyUnit
		group.stackValue = policyUnit * group.count
		return
	end
	local display = unitPrice
	if type(display) ~= "number" then
		display = policyUnit
	end
	group.displayUnit = display
	group.stackValue = (type(display) == "number" and display or 0) * group.count
end

local function PlaceGroup(group, binding, visible, lists)
	local unitPrice = group.unitPrice
	local vendorPrice = group.vendorPrice
	local priced = group.priced
	if visible and type(unitPrice) == "number" then
		lists.ahPriced = lists.ahPriced + 1
	end
	if visible and priced ~= true then
		if group.unpricedReason == nil then
			group.unpricedReason = "no_quote"
		end
		group.reasonLabel = ReasonLabel(group.unpricedReason)
		lists.unpriced[#lists.unpriced + 1] = group
	elseif visible and binding == "soulbound" and type(vendorPrice) == "number" then
		lists.ranked[#lists.ranked + 1] = group
	elseif visible and binding ~= "soulbound" and priced then
		lists.ranked[#lists.ranked + 1] = group
	end
	if visible and type(unitPrice) == "number" then
		if type(group.age) ~= "number" then
			lists.staleCount = lists.staleCount + 1
			group.ageState = "unknown"
			lists.stale[#lists.stale + 1] = group
		elseif group.age >= STALE_DAYS then
			lists.staleCount = lists.staleCount + 1
			group.ageState = "stale"
			lists.stale[#lists.stale + 1] = group
		else
			group.ageState = "fresh"
		end
	end
end

function Items.Rank(snapshot, opts)
	opts = opts or {}
	local location = opts.location or "all"
	local binding = opts.binding or "unbound"
	local filter = opts.filter or ""
	local now = opts.now
	if type(now) ~= "number" then
		now = HuckIdentity.StoreValue(SafeCall(GetServerTime))
	end
	local prices
	local wealth
	if type(snapshot) == "table" then
		prices = snapshot.prices
		wealth = snapshot.wealth
	end
	local priceMap = PriceMap(prices)
	local providerPresent = type(prices) == "table"
	if providerPresent ~= true and (HuckShots == nil or HuckShots.IsDemo() ~= true) then
		if HuckCapture ~= nil and type(HuckCapture.AuctionatorPresent) == "function" then
			providerPresent = HuckCapture.AuctionatorPresent() == true
		end
	end
	local groups = CollectOwned(snapshot)
	local lists = {
		ranked = {},
		unpriced = {},
		stale = {},
		ahPriced = 0,
		staleCount = 0,
	}
	local i = 1
	while i <= #groups do
		local group = groups[i]
		FillQuote(group, priceMap, prices, now, snapshot)
		SetStackValue(group, binding, group.unitPrice, group.vendorPrice, group.policyUnit)
		group.unpricedReason = UnpricedReason(providerPresent, group.queried, group.unitPrice, group.vendorPrice)
		local visible = LocationOk(group.location, location) and BindingOk(group.bound, binding) and MatchesFilter(group.name, filter)
		PlaceGroup(group, binding, visible, lists)
		i = i + 1
	end
	local ranked = SortCopy(lists.ranked)
	table.sort(lists.unpriced, CompareGroups)
	table.sort(lists.stale, function(a, b)
		local aa = a.age
		local bb = b.age
		if type(aa) ~= "number" and type(bb) ~= "number" then
			return CompareGroups(a, b)
		end
		if type(aa) ~= "number" then
			return false
		end
		if type(bb) ~= "number" then
			return true
		end
		if aa ~= bb then
			return aa > bb
		end
		return CompareGroups(a, b)
	end)
	local topTotal = 0
	local t = 1
	while t <= #ranked do
		topTotal = topTotal + ranked[t].stackValue
		t = t + 1
	end
	local shown = #ranked
	local coverage
	if type(snapshot) == "table" then
		coverage = snapshot.priceCoverage
	end
	return {
		location = location,
		binding = binding,
		filter = filter,
		ranked = ranked,
		unpriced = lists.unpriced,
		stale = lists.stale,
		ahPriced = lists.ahPriced,
		unpricedCount = #lists.unpriced,
		staleCount = lists.staleCount,
		ownedCount = #groups,
		shown = shown,
		topTotal = topTotal,
		staleDays = STALE_DAYS,
		providerPresent = providerPresent,
		coverage = coverage,
		wealth = wealth,
		pricesMissing = prices == nil,
	}
end

local function LiveCharacter()
	return HuckIdentity.Live()
end

local function SameLivedCharacter(snapChar, live)
	return HuckIdentity.Same(snapChar, live)
end

function Items.Model()
	local snapshot
	if HuckCapture ~= nil and HuckCapture.Select ~= nil then
		snapshot = HuckCapture.Select().snapshot
	elseif HuckShots ~= nil and HuckShots.IsDemo() == true then
		snapshot = HuckShots.ViewSnapshot()
	elseif type(HuckDB) == "table" then
		snapshot = HuckDB.latest
		local live = LiveCharacter()
		if type(snapshot) == "table" and not SameLivedCharacter(snapshot.character, live) then
			snapshot = nil
		end
	end
	local model = Items.Rank(snapshot, {
		location = Items.location,
		binding = Items.binding,
		filter = Items.filterText,
	})
	Items.lastModel = model
	return model
end

local function SetShown(region, on)
	Theme.SetShown(region, on)
end

local function PaintDot(tex, rgb)
	Theme.SetFill(tex, rgb or MUTED, 1)
end

local function HideRow(row)
	if row == nil or row.parent == nil then
		return
	end
	row.parent:Hide()
end

local function ShowRow(row)
	if row == nil or row.parent == nil then
		return
	end
	row.parent:Show()
end

local function MakeCell(parent, x, w)
	local cell = CreateFrame("Frame", nil, parent)
	cell:SetPoint("LEFT", parent, "LEFT", x, 0)
	cell:SetSize(w, ROW_H)
	return cell
end

local function MakeItemRow(parent, y, alt)
	local rowFrame = Theme.ActionRow(parent, GRID_W, ROW_H, { alt = alt == true })
	rowFrame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
	local row = { parent = rowFrame }
	row.itemCell = MakeCell(rowFrame, COL_ITEM, COL_ITEM_W)
	row.itemIcon = Theme.ItemIcon(row.itemCell, Theme.ICON_ITEMS)
	row.itemIcon.frame:SetPoint("LEFT", row.itemCell, "LEFT", 16, 0)
	row.icon = row.itemIcon.icon
	row.name = Theme.Text(row.itemCell, "body", 12, TEXT, COL_ITEM_W - Theme.ICON_ITEMS - 18 - NAME_GAP - 4)
	row.name:SetPoint("LEFT", row.itemIcon.frame, "RIGHT", NAME_GAP, 0)
	row.qtyCell = MakeCell(rowFrame, COL_QTY, COL_QTY_W)
	row.qty = Theme.Label(row.qtyCell, "number", 12, TEXT)
	row.qty:SetPoint("RIGHT", row.qtyCell, "RIGHT", -2, 0)
	if row.qty.SetJustifyH then
		row.qty:SetJustifyH("RIGHT")
	end
	if row.qty.SetWidth then
		row.qty:SetWidth(COL_QTY_W - 4)
	end
	row.whereCell = MakeCell(rowFrame, COL_WHERE, COL_WHERE_W)
	row.whereChip = Theme.Tag(row.whereCell, "Bags", { width = 46, height = 20, fontSize = 11 })
	row.whereChip:SetPoint("LEFT", row.whereCell, "LEFT", 4, 0)
	row.where = row.whereChip.label
	row.unitCell = MakeCell(rowFrame, COL_UNIT, COL_UNIT_W)
	row.unit = MakeMoney(row.unitCell, GameFontNormalSmall, 8)
	Theme.PlaceMoneyRight(row.unit, row.unitCell, "RIGHT", 0, 0)
	row.stackCell = MakeCell(rowFrame, COL_STACK, COL_STACK_W)
	row.stack = MakeMoney(row.stackCell, GameFontNormalSmall, 8)
	Theme.PlaceMoneyRight(row.stack, row.stackCell, "RIGHT", 0, 0)
	row.ageCell = MakeCell(rowFrame, COL_AGE, COL_AGE_W)
	row.age = Theme.Label(row.ageCell, "number", 11, MUTED)
	if row.age.SetWidth then
		row.age:SetWidth(COL_AGE_W - 12)
	end
	if row.age.SetJustifyH then
		row.age:SetJustifyH("RIGHT")
	end
	row.age:SetPoint("RIGHT", row.ageCell, "RIGHT", 0, 0)
	row.ageDot = Theme.Dot(row.ageCell, 6, RED)
	row.ageDot:SetPoint("RIGHT", row.age, "LEFT", -4, 0)
	row.ageDot:Hide()
	row.rule = Theme.Hairline(rowFrame, Theme.BORDER_SUBTLE)
	row.rule:SetPoint("BOTTOMLEFT", rowFrame, "BOTTOMLEFT", 0, 0)
	row.rule:SetSize(GRID_W, 1)
	Theme.Hover(rowFrame, function()
		return row.fullName or "Item"
	end, function()
		return row.hoverLines
	end)
	return row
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
		views.rows[ri] = MakeItemRow(views.scrollChild, -((ri - 1) * ROW_H), (ri % 2) == 0)
	end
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

local function UpdateScrollRange(views, rowCount)
	local contentH = VIEW_H
	if type(rowCount) == "number" and rowCount * ROW_H > contentH then
		contentH = rowCount * ROW_H
	end
	if views.scrollChild ~= nil and views.scrollChild.SetHeight then
		views.scrollChild:SetHeight(contentH)
	end
	local maxScroll = contentH - VIEW_H
	if maxScroll < 0 then
		maxScroll = 0
	end
	local slider = views.slider
	local scroll = views.scroll
	if slider ~= nil and slider.SetMinMaxValues then
		slider:SetMinMaxValues(0, maxScroll)
	end
	local cur = 0
	if scroll ~= nil and scroll.GetVerticalScroll then
		cur = scroll:GetVerticalScroll() or 0
	end
	cur = ClampScroll(cur, 0, maxScroll)
	if slider ~= nil and slider.SetValue then
		slider:SetValue(cur)
	elseif scroll ~= nil and scroll.SetVerticalScroll then
		scroll:SetVerticalScroll(cur)
	end
	if slider ~= nil then
		if maxScroll > 0 then
			if slider.Show then
				slider:Show()
			end
		elseif slider.Hide then
			slider:Hide()
		end
	end
end

local function QtyLabel(count)
	return tostring(Floor(count) or 0)
end

local function CountedName(group)
	local name = group.name or "Item"
	return name .. " x" .. QtyLabel(group.count)
end

local function UpdateUnpricedScroll(views, rowCount)
	local contentH = SIDE_VIEW_H
	if type(rowCount) == "number" and rowCount * SIDE_ROW_H > contentH then
		contentH = rowCount * SIDE_ROW_H
	end
	if views.unpricedChild ~= nil and views.unpricedChild.SetHeight then
		views.unpricedChild:SetHeight(contentH)
	end
	local maxScroll = contentH - SIDE_VIEW_H
	if maxScroll < 0 then
		maxScroll = 0
	end
	local scroll = views.unpricedScroll
	local slider = views.unpricedSlider
	if slider ~= nil and slider.SetMinMaxValues then
		slider:SetMinMaxValues(0, maxScroll)
	end
	local cur = 0
	if scroll ~= nil and scroll.GetVerticalScroll then
		cur = scroll:GetVerticalScroll() or 0
	end
	cur = ClampScroll(cur, 0, maxScroll)
	if slider ~= nil and slider.SetValue then
		slider:SetValue(cur)
	elseif scroll ~= nil and scroll.SetVerticalScroll then
		scroll:SetVerticalScroll(cur)
	end
	SetShown(slider, maxScroll > 0)
end

local function MakeSideRow(parent, y, kind, x, width)
	if type(x) ~= "number" then
		x = 12
	end
	local rowW = type(width) == "number" and width or 282
	local rowFrame = CreateFrame("Frame", nil, parent)
	rowFrame:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	rowFrame:SetSize(rowW, SIDE_ROW_H)
	local row = { parent = rowFrame, kind = kind }
	row.name = Theme.Text(rowFrame, "body", 11, TEXT, rowW - 108)
	row.name:SetPoint("LEFT", rowFrame, "LEFT", 0, 0)
	row.pill = Theme.Tag(rowFrame, "", { height = 20, fontSize = 10 })
	row.pill:SetPoint("RIGHT", rowFrame, "RIGHT", 0, 0)
	return row
end

local function EnsureUnpricedRows(views, n)
	if views.unpricedRows == nil then
		views.unpricedRows = {}
	end
	if type(n) ~= "number" or n < 0 then
		n = 0
	end
	while #views.unpricedRows < n do
		local ui = #views.unpricedRows + 1
		views.unpricedRows[ui] = MakeSideRow(views.unpricedChild, -((ui - 1) * SIDE_ROW_H), "unpriced", 0, 282)
	end
end

function Items.Refresh()
	if Items.views == nil then
		return
	end
	local model = Items.Model()
	local views = Items.views
	if views.locSeg ~= nil then
		views.locSeg:SetSelected(model.location, true)
	end
	if views.bindSeg ~= nil then
		views.bindSeg:SetSelected(model.binding, true)
	end
	if model.binding == "soulbound" then
		SetText(views.title, "Top owned items by vendor stack value")
		SetText(views.unitHead, "Unit (vendor)")
	elseif model.binding == "both" then
		SetText(views.title, "Top owned items by stack value")
		SetText(views.unitHead, "Unit")
	else
		SetText(views.title, "Top owned items by AH stack value")
		SetText(views.unitHead, "Unit (AH)")
	end
	Theme.PaintStatusPill(views.pillAh, "live", tostring(model.ahPriced) .. " AH-priced")
	Theme.PaintStatusPill(views.pillUnpriced, "muted", tostring(model.unpricedCount) .. " unpriced")
	Theme.PaintStatusPill(
		views.pillStale,
		model.staleCount > 0 and "stale" or "muted",
		tostring(model.staleCount) .. " stale \226\137\165" .. tostring(STALE_DAYS) .. "d"
	)
	if views.pillRow ~= nil then
		views.pillRow:Layout()
	end
	EnsureRows(views, #model.ranked)
	local r = 1
	while r <= #views.rows do
		local group = model.ranked[r]
		local row = views.rows[r]
		if group == nil then
			HideRow(row)
		else
			ShowRow(row)
			row.fullName = group.name
			SetText(row.name, group.name)
			SetColor(row.name, QualityColor(group.quality))
			if row.itemIcon then
				Theme.PaintItemIcon(row.itemIcon, group.itemId, group.quality)
			end
			SetText(row.qty, QtyLabel(group.count))
			local loc = LOC_LABEL[group.location] or ""
			Theme.PaintTag(row.whereChip, loc, Theme.TEXT_SECONDARY, Theme.WELL)
			PaintMoney(row.unit, group.displayUnit)
			PaintMoney(row.stack, group.stackValue)
			local ageText = FormatAge(group.age) or ""
			row.hoverLines = { loc, "Qty " .. QtyLabel(group.count) }
			if group.ageState == "unknown" then
				SetText(row.age, "unknown")
				SetColor(row.age, GOLD)
				SetShown(row.ageDot, true)
				PaintDot(row.ageDot, GOLD)
				row.hoverLines[#row.hoverLines + 1] = "unknown age"
			elseif group.ageState == "stale" then
				SetText(row.age, ageText .. " stale")
				SetColor(row.age, RED)
				SetShown(row.ageDot, true)
				PaintDot(row.ageDot, RED)
				row.hoverLines[#row.hoverLines + 1] = ageText .. " stale"
			else
				SetText(row.age, ageText)
				SetColor(row.age, MUTED)
				SetShown(row.ageDot, false)
				if ageText ~= "" then
					row.hoverLines[#row.hoverLines + 1] = ageText
				end
			end
		end
		r = r + 1
	end
	UpdateScrollRange(views, #model.ranked)
	SetText(views.tableNote, "Showing " .. tostring(model.shown) .. " of " .. tostring(#model.ranked))
	PaintMoney(views.topTotal, model.shown > 0 and model.topTotal or 0)
	SetText(views.topLabel, "Filtered total")
	SetText(views.unpricedTitle, "Unpriced  " .. tostring(model.unpricedCount))
	local totalUnpriced = #model.unpriced
	local limit = MAX_SIDE
	if Items.showAllUnpriced then
		limit = totalUnpriced
	end
	EnsureUnpricedRows(views, limit)
	local u = 1
	while u <= #views.unpricedRows do
		local row = views.unpricedRows[u]
		local group = model.unpriced[u]
		if group == nil or u > limit then
			HideRow(row)
		else
			ShowRow(row)
			SetText(row.name, CountedName(group))
			SetColor(row.name, QualityColor(group.quality))
			Theme.PaintTag(row.pill, group.reasonLabel or "", MUTED, Theme.WELL)
		end
		u = u + 1
	end
	UpdateUnpricedScroll(views, limit)
	local more = #model.unpriced - limit
	if more > 0 then
		SetText(views.unpricedMore, "+" .. tostring(more) .. " more")
		SetShown(views.unpricedMore, true)
		views.showAll:SetButtonText("show all")
		SetShown(views.showAll, true)
	else
		SetText(views.unpricedMore, "")
		SetShown(views.unpricedMore, false)
		if Items.showAllUnpriced then
			views.showAll:SetButtonText("show less")
			SetShown(views.showAll, true)
		else
			views.showAll:SetButtonText("")
			SetShown(views.showAll, false)
		end
	end
	SetText(views.staleTitle, "Stale prices  \226\137\165" .. tostring(STALE_DAYS) .. " days")
	if model.staleCount == 0 then
		SetText(views.staleEmpty, "None")
		SetShown(views.staleEmpty, true)
	else
		SetText(views.staleEmpty, "")
		SetShown(views.staleEmpty, false)
	end
	local s = 1
	while s <= MAX_SIDE do
		local row = views.staleRows[s]
		local group = model.stale[s]
		if group == nil then
			HideRow(row)
		else
			ShowRow(row)
			SetText(row.name, CountedName(group))
			SetColor(row.name, QualityColor(group.quality))
			if group.ageState == "unknown" then
				Theme.PaintTag(row.pill, "unknown age", GOLD, Theme.WELL)
			else
				Theme.PaintTag(row.pill, FormatAge(group.age) or "", RED, Theme.PILL_STALE_BG)
			end
		end
		s = s + 1
	end
	SetText(views.staleHint, "Scan the AH to refresh")
end

function Items.SetLocation(location)
	Items.location = location
	Items.Refresh()
end

function Items.SetBinding(binding)
	Items.binding = binding
	Items.Refresh()
end

function Items.SetFilter(text)
	if type(text) ~= "string" then
		text = ""
	end
	Items.filterText = text
	Items.Refresh()
end

function Items.ToggleShowAll()
	Items.showAllUnpriced = not Items.showAllUnpriced
	Items.Refresh()
end

function Items.PrintHelp()
	pcall(print, "Huck prices: Auctionator quotes 7 days or older are stale. Unknown age is a separate state.")
	pcall(print, "Scan the AH yourself if you want fresher prices. The add-on does not scan. /huck after a scan is advice only.")
end

function Items.ResetView()
	Items.location = "all"
	Items.binding = "unbound"
	Items.filterText = ""
	Items.showAllUnpriced = false
	if Items.views ~= nil and Items.views.filter ~= nil and Items.views.filter.SetText then
		Items.views.filter:SetText("")
	end
end

function Items.Build(parent)
	if Items.views ~= nil then
		return Items.views
	end
	local views = { root = parent }
	views.locSeg = Theme.SegmentedControl(parent, {
		{ id = "all", label = "All", width = 44 },
		{ id = "bags", label = "Bags", width = 50 },
		{ id = "bank", label = "Bank", width = 50 },
		{ id = "gear", label = "Gear", width = 50 },
	}, {
		height = 26,
		selected = "all",
		onChange = function(id)
			Items.SetLocation(id)
		end,
	})
	views.locSeg:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, -10)
	views.locAll = views.locSeg.byId.all
	views.locBags = views.locSeg.byId.bags
	views.locBank = views.locSeg.byId.bank
	views.locGear = views.locSeg.byId.gear

	views.bindSeg = Theme.SegmentedControl(parent, {
		{ id = "unbound", label = "Unbound", width = 72 },
		{ id = "soulbound", label = "Soulbound", width = 82 },
		{ id = "both", label = "Both", width = 50 },
	}, {
		height = 26,
		selected = "unbound",
		onChange = function(id)
			Items.SetBinding(id)
		end,
	})
	views.bindSeg:SetPoint("LEFT", views.locSeg, "RIGHT", 10, 0)
	views.bindUnbound = views.bindSeg.byId.unbound
	views.bindSoul = views.bindSeg.byId.soulbound
	views.bindBoth = views.bindSeg.byId.both

	local filter = CreateFrame("EditBox", nil, parent)
	filter:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -16, -10)
	filter:SetSize(220, 26)
	Theme.TextInput(filter, { size = 12, placeholder = "Filter items..." })
	if filter.SetMaxLetters then
		filter:SetMaxLetters(40)
	end
	if filter.SetText then
		filter:SetText("")
	end
	filter:HookScript("OnTextChanged", function(self)
		local text = self.GetText and (self:GetText() or "") or ""
		Items.SetFilter(text)
	end)
	views.filter = filter
	views.filterHint = filter.placeholder

	views.title = Theme.Label(parent, "title", 12, Theme.ACCENT)
	views.title:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, -46)
	SetText(views.title, "Top owned items by AH stack value")

	local pillRow = Theme.Row(parent, 8)
	pillRow:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -16, -42)
	views.pillRow = pillRow
	views.pillAh = pillRow:Add(Theme.StatusPill(parent, "0 AH-priced"))
	views.pillUnpriced = pillRow:Add(Theme.StatusPill(parent, "0 unpriced"))
	views.pillStale = pillRow:Add(Theme.StatusPill(parent, "0 stale \226\137\1657d"))
	pillRow:Layout()

	-- Left Split Pane: Valuation Table (592 x 426)
	local tableCard = Card(parent, 16, -72, TABLE_W, 426)
	views.tableCard = tableCard
	local header = CreateFrame("Frame", nil, tableCard)
	header:SetPoint("TOPLEFT", tableCard, "TOPLEFT", TABLE_PAD, -6)
	header:SetSize(GRID_W, 26)
	local function Head(text, x, w, justify)
		local fs = Theme.Label(header, "title", 10, MUTED)
		if justify == "RIGHT" then
			fs:SetPoint("RIGHT", header, "LEFT", x + w, 0)
			if fs.SetJustifyH then
				fs:SetJustifyH("RIGHT")
			end
			if fs.SetWidth then
				fs:SetWidth(w)
			end
		else
			fs:SetPoint("LEFT", header, "LEFT", x, 0)
			if fs.SetWidth then
				fs:SetWidth(w)
			end
		end
		SetText(fs, text)
		return fs
	end
	views.itemHead = Head("Item", COL_ITEM, COL_ITEM_W, "LEFT")
	views.qtyHead = Head("Qty", COL_QTY, COL_QTY_W, "RIGHT")
	views.whereHead = Head("Where", COL_WHERE + 4, COL_WHERE_W - 4, "LEFT")
	views.unitHead = Head("Unit (AH)", COL_UNIT, COL_UNIT_W, "RIGHT")
	views.stackHead = Head("Stack value", COL_STACK, COL_STACK_W, "RIGHT")
	views.ageHead = Head("Price age", COL_AGE, COL_AGE_W, "RIGHT")

	local scroll = CreateFrame("ScrollFrame", nil, tableCard)
	scroll:SetPoint("TOPLEFT", tableCard, "TOPLEFT", TABLE_PAD, -34)
	scroll:SetSize(GRID_W, VIEW_H)
	if scroll.EnableMouse then
		scroll:EnableMouse(true)
	end
	if scroll.EnableMouseWheel then
		scroll:EnableMouseWheel(true)
	end
	local child = CreateFrame("Frame", nil, scroll)
	child:SetSize(GRID_W, VIEW_H)
	scroll:SetScrollChild(child)
	views.scroll = scroll
	views.scrollChild = child
	local slider = Theme.ThinSlider(tableCard, VIEW_H, ROW_H)
	slider:SetPoint("TOPRIGHT", tableCard, "TOPRIGHT", -6, -34)
	views.sliderThumb = slider.themeThumb
	views.slider = slider
	views.rows = {}
	EnsureRows(views, MAX_TOP)
	slider:SetScript("OnValueChanged", function(self, value)
		if type(value) ~= "number" and self.GetValue then
			value = self:GetValue()
		end
		local minV, maxV = 0, 0
		if self.GetMinMaxValues then
			minV, maxV = self:GetMinMaxValues()
		end
		value = ClampScroll(value, minV, maxV)
		if views.scroll ~= nil and views.scroll.SetVerticalScroll then
			views.scroll:SetVerticalScroll(value)
		end
	end)
	local function OnWheel(self, delta)
		if type(delta) ~= "number" then
			delta = 0
		end
		local cur = self.GetVerticalScroll and (self:GetVerticalScroll() or 0) or 0
		local minV, maxV = 0, 0
		if views.slider ~= nil and views.slider.GetMinMaxValues then
			minV, maxV = views.slider:GetMinMaxValues()
		end
		local nextScroll = ClampScroll(cur - (delta * ROW_H), minV, maxV)
		if views.slider ~= nil and views.slider.SetValue then
			views.slider:SetValue(nextScroll)
		elseif self.SetVerticalScroll then
			self:SetVerticalScroll(nextScroll)
		end
	end
	scroll:SetScript("OnMouseWheel", OnWheel)
	if tableCard.EnableMouseWheel then
		tableCard:EnableMouseWheel(true)
	end
	tableCard:SetScript("OnMouseWheel", function(_, delta)
		OnWheel(scroll, delta)
	end)
	views.tableNote = Theme.Label(tableCard, "body", 11, MUTED)
	views.tableNote:SetPoint("BOTTOMLEFT", tableCard, "BOTTOMLEFT", TABLE_PAD, 10)
	Theme.Hover(views.tableNote, "Items", {
		"Same item in bags and bank is listed in each place, not merged.",
	})
	views.topLabel = Theme.Label(tableCard, "body", 11, MUTED)
	views.topLabel:SetPoint("BOTTOMRIGHT", tableCard, "BOTTOMRIGHT", -118, 10)
	SetText(views.topLabel, "Filtered total")
	views.topTotal = MakeMoney(tableCard, GameFontNormalSmall, 8)
	Theme.PlaceMoneyRight(views.topTotal, tableCard, "BOTTOMRIGHT", -TABLE_PAD, 12)

	-- Right Stacked Side Wells: Unpriced (320 x 224) + Stale (320 x 192)
	local unpricedCard = Card(parent, 620, -72, 320, SIDE_CARD_H)
	views.unpricedCard = unpricedCard
	views.unpricedDot = Theme.Dot(unpricedCard, 7, MUTED)
	views.unpricedDot:SetPoint("TOPLEFT", unpricedCard, "TOPLEFT", 12, -13)
	views.unpricedTitle = Theme.Label(unpricedCard, "title", 11, Theme.ACCENT)
	views.unpricedTitle:SetPoint("LEFT", views.unpricedDot, "RIGHT", 6, 0)
	SetText(views.unpricedTitle, "Unpriced  0")
	views.unpricedNote = Theme.Text(unpricedCard, "body", 11, MUTED, 296)
	views.unpricedNote:SetPoint("TOPLEFT", unpricedCard, "TOPLEFT", 12, -28)
	SetText(views.unpricedNote, "Missing AH quote: never treated as worthless")

	local unpricedScroll = CreateFrame("ScrollFrame", nil, unpricedCard)
	unpricedScroll:SetPoint("TOPLEFT", unpricedCard, "TOPLEFT", 12, -48)
	unpricedScroll:SetSize(282, SIDE_VIEW_H)
	if unpricedScroll.EnableMouse then
		unpricedScroll:EnableMouse(true)
	end
	if unpricedScroll.EnableMouseWheel then
		unpricedScroll:EnableMouseWheel(true)
	end
	local unpricedChild = CreateFrame("Frame", nil, unpricedScroll)
	unpricedChild:SetSize(282, SIDE_VIEW_H)
	unpricedScroll:SetScrollChild(unpricedChild)
	views.unpricedScroll = unpricedScroll
	views.unpricedChild = unpricedChild
	local unpricedSlider = Theme.ThinSlider(unpricedCard, SIDE_VIEW_H, SIDE_ROW_H)
	unpricedSlider:SetPoint("TOPRIGHT", unpricedCard, "TOPRIGHT", -6, -48)
	views.unpricedSlider = unpricedSlider
	unpricedSlider:SetScript("OnValueChanged", function(self, value)
		if type(value) ~= "number" and self.GetValue then
			value = self:GetValue()
		end
		local minV, maxV = 0, 0
		if self.GetMinMaxValues then
			minV, maxV = self:GetMinMaxValues()
		end
		unpricedScroll:SetVerticalScroll(ClampScroll(value, minV, maxV))
	end)
	views.unpricedRows = {}
	EnsureUnpricedRows(views, MAX_SIDE)
	unpricedScroll:SetScript("OnMouseWheel", function(self, delta)
		if type(delta) ~= "number" then
			delta = 0
		end
		local cur = self.GetVerticalScroll and (self:GetVerticalScroll() or 0) or 0
		local minV, maxV = 0, 0
		if unpricedSlider.GetMinMaxValues then
			minV, maxV = unpricedSlider:GetMinMaxValues()
		end
		local nextVal = ClampScroll(cur - (delta * SIDE_ROW_H), minV, maxV)
		unpricedSlider:SetValue(nextVal)
	end)
	views.unpricedMore = Theme.Label(unpricedCard, "body", 11, MUTED)
	views.unpricedMore:SetPoint("BOTTOMLEFT", unpricedCard, "BOTTOMLEFT", 12, 12)
	views.showAll = Theme.Button(unpricedCard, "show all", {
		variant = "secondary",
		width = 76,
		height = 22,
		fontSize = 11,
		onClick = function()
			Items.ToggleShowAll()
		end,
	})
	views.showAll:SetPoint("BOTTOMRIGHT", unpricedCard, "BOTTOMRIGHT", -12, 8)
	views.showAllLabel = views.showAll.label

	local staleCard = Card(parent, 620, -306, 320, 192)
	views.staleCard = staleCard
	views.staleDot = Theme.Dot(staleCard, 7, RED)
	views.staleDot:SetPoint("TOPLEFT", staleCard, "TOPLEFT", 12, -13)
	views.staleTitle = Theme.Label(staleCard, "title", 11, RED)
	views.staleTitle:SetPoint("LEFT", views.staleDot, "RIGHT", 6, 0)
	SetText(views.staleTitle, "Stale prices  \226\137\1657 days")
	views.staleEmpty = Theme.Label(staleCard, "body", 11, MUTED)
	views.staleEmpty:SetPoint("TOPLEFT", staleCard, "TOPLEFT", 12, -38)
	SetText(views.staleEmpty, "None")
	views.staleRows = {}
	local si = 1
	while si <= MAX_SIDE do
		views.staleRows[si] = MakeSideRow(staleCard, -34 - ((si - 1) * SIDE_ROW_H), "stale", 12, 296)
		si = si + 1
	end
	views.staleHint = Theme.Label(staleCard, "body", 11, MUTED)
	views.staleHint:SetPoint("BOTTOMLEFT", staleCard, "BOTTOMLEFT", 12, 12)
	SetText(views.staleHint, "Scan the AH to refresh")
	Theme.Hover(views.staleHint, "Stale prices", {
		"Quotes 7 days or older are stale. Unknown age is a separate state.",
		"Scan the AH yourself. The add-on does not scan.",
	})
	local help = Theme.Button(staleCard, "help", {
		variant = "secondary",
		width = 48,
		height = 22,
		fontSize = 11,
		onClick = function()
			Items.PrintHelp()
		end,
	})
	help:SetPoint("BOTTOMRIGHT", staleCard, "BOTTOMRIGHT", -12, 8)
	views.help = help

	Items.views = views
	return views
end

Items.STALE_DAYS = STALE_DAYS
Items.MAX_TOP = MAX_TOP
Items.MAX_SIDE = MAX_SIDE
Items.SIDE_ROW_H = SIDE_ROW_H
Items.SIDE_VIEW_H = SIDE_VIEW_H
Items.SIDE_CARD_H = SIDE_CARD_H
Items.ROW_H = ROW_H
Items.GRID = {
	width = GRID_W,
	tablePad = TABLE_PAD,
	tableW = TABLE_W,
	item = COL_ITEM,
	itemW = COL_ITEM_W,
	qty = COL_QTY,
	qtyW = COL_QTY_W,
	where = COL_WHERE,
	whereW = COL_WHERE_W,
	unit = COL_UNIT,
	unitW = COL_UNIT_W,
	stack = COL_STACK,
	stackW = COL_STACK_W,
	age = COL_AGE,
	ageW = COL_AGE_W,
	sliderW = Theme.SLIDER_W,
}

HuckItems = Items
