local ICON = "Interface\\Icons\\INV_Misc_Bag_08"
local TRACK = "Interface\\Buttons\\WHITE8X8"
local HEADER_MARK = "|cffFFD100Huck|r"
local DIVIDER_MARK = "|cff4A5066"
local AH_LABEL = "AH price"
local BAR_W = 60
local BAR_H = 5

local WHITE = { 1, 1, 1 }
local HUCK_GOLD = { 1, 209 / 255, 0 }
local TRACK_RGB = { 42 / 255, 45 / 255, 58 / 255 }
local DIVIDER_TINT = { 74, 80, 102 }
local BAR_TINT = { 42, 45, 58 }

local PILL = {
	ah = { text = "SELL ON AH", hex = "56B4E9", rgb = { 86 / 255, 180 / 255, 233 / 255 } },
	vendor = { text = "VENDOR", hex = "A8ABB3", rgb = { 168 / 255, 171 / 255, 179 / 255 } },
	disenchant = { text = "DISENCHANT", hex = "B970F5", rgb = { 185 / 255, 112 / 255, 245 / 255 } },
	keep = { text = "KEEP", hex = "F0E442", rgb = { 240 / 255, 228 / 255, 66 / 255 } },
}

local RUNNER_LABEL = {
	ah = "AH",
	vendor = "Vendor",
	disenchant = "Disenchant",
}

local hooked = {}
local painted = {}
local lastSlot = {}
local lastProbe = nil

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

local function BindKey(bound)
	if bound == true then
		return "true"
	end
	if bound == false then
		return "false"
	end
	return "unknown"
end

local function DecisionKey(itemId, location, bound)
	return tostring(itemId) .. "\0" .. tostring(location) .. "\0" .. BindKey(bound)
end

local function ItemIdFromLink(link)
	if type(link) ~= "string" then
		return nil
	end
	return tonumber(string.match(link, "item:(%d+)"))
end

local function LocationOfBag(bag)
	if type(bag) ~= "number" then
		return nil
	end
	if bag >= 0 and bag <= 5 then
		return "bags"
	end
	return "bank"
end

local function FloorPercent(runnerCopper, bestCopper)
	if type(runnerCopper) ~= "number" or type(bestCopper) ~= "number" or bestCopper <= 0 then
		return nil
	end
	return math.floor(runnerCopper / bestCopper * 100 + 0.5)
end

local function BlockFromItem(item)
	if type(item) ~= "table" then
		return nil
	end
	local verdict = item.verdict
	local pill = PILL[verdict]
	if pill == nil then
		verdict = "keep"
		pill = PILL.keep
	end
	local ahCopper
	if type(item.unitPrice) == "number" and item.bound == false then
		ahCopper = item.unitPrice
	end
	local runner
	if verdict ~= "keep" then
		local label = RUNNER_LABEL[item.runnerKind]
		local percent = FloorPercent(item.runnerCopper, item.bestCopper)
		if type(label) == "string" and type(percent) == "number" then
			runner = { text = label .. " " .. tostring(percent) .. "% of best" }
		end
	end
	return {
		verdict = verdict,
		pill = pill,
		ahCopper = ahCopper,
		runner = runner,
	}
end

local function CoinString(copper)
	if type(copper) ~= "number" or type(GetCoinTextureString) ~= "function" then
		return nil
	end
	local text = HuckIdentity.StoreValue(SafeCall(GetCoinTextureString, copper))
	if type(text) ~= "string" or text == "" then
		return nil
	end
	return text
end

local function TooltipAllowed(tooltip)
	return tooltip == GameTooltip or tooltip == ItemRefTooltip
end

local function LineCount(tooltip)
	if type(tooltip) ~= "table" then
		return 0
	end
	if type(tooltip.NumLines) == "function" then
		local n = tooltip:NumLines()
		if type(n) == "number" then
			return n
		end
	end
	if type(tooltip.lines) == "table" then
		return #tooltip.lines
	end
	return 0
end

local function LineText(fontString)
	if type(fontString) ~= "table" or type(fontString.GetText) ~= "function" then
		return nil
	end
	return HuckIdentity.StoreValue(SafeCall(fontString.GetText, fontString))
end

local function WhiteStrip(height, width, tint)
	return "|T" .. TRACK .. ":" .. tostring(height) .. ":" .. tostring(width)
		.. ":0:0:8:8:0:8:0:8:"
		.. tostring(tint[1]) .. ":" .. tostring(tint[2]) .. ":" .. tostring(tint[3])
		.. "|t"
end

local function LineAt(tooltip, i)
	if type(tooltip) == "table" and type(tooltip.lines) == "table" and type(tooltip.lines[i]) == "table" then
		return tooltip.lines[i]
	end
	local name
	if type(tooltip) == "table" and type(tooltip.GetName) == "function" then
		name = tooltip:GetName()
	end
	if type(name) ~= "string" then
		return nil
	end
	local left = LineText(_G[name .. "TextLeft" .. tostring(i)])
	local right = LineText(_G[name .. "TextRight" .. tostring(i)])
	if left == nil and right == nil then
		return nil
	end
	return { left = left, right = right }
end

local function IsHuckLine(line)
	if type(line) ~= "table" then
		return false
	end
	local left = line.left
	local right = line.right
	if type(left) == "string" then
		if string.sub(left, 1, #DIVIDER_MARK) == DIVIDER_MARK then
			return true
		end
		if string.find(left, HuckTooltip.HEADER_MARK, 1, true) ~= nil then
			return true
		end
		if left == HuckTooltip.AH_LABEL then
			return true
		end
		if string.find(left, TRACK, 1, true) ~= nil then
			return true
		end
	end
	if type(right) == "string" and string.find(right, "% of best", 1, true) ~= nil then
		return true
	end
	return false
end

local function HasHuckLine(tooltip)
	local n = LineCount(tooltip)
	local i = 1
	while i <= n do
		if IsHuckLine(LineAt(tooltip, i)) then
			return true
		end
		i = i + 1
	end
	return false
end

local function StripHuckLines(tooltip)
	painted[tooltip] = nil
	lastSlot[tooltip] = nil
	if type(tooltip) ~= "table" or type(tooltip.lines) ~= "table" then
		return
	end
	local kept = {}
	local i = 1
	while i <= #tooltip.lines do
		local line = tooltip.lines[i]
		if not IsHuckLine(line) then
			kept[#kept + 1] = line
		end
		i = i + 1
	end
	tooltip.lines = kept
end

local function StyleAdded(tooltip, font)
	local name
	if type(tooltip.GetName) == "function" then
		name = tooltip:GetName()
	end
	if type(name) ~= "string" then
		return
	end
	local index = LineCount(tooltip)
	local left = _G[name .. "TextLeft" .. tostring(index)]
	if type(left) == "table" and type(left.SetFontObject) == "function" then
		left:SetFontObject(font)
	end
	local right = _G[name .. "TextRight" .. tostring(index)]
	if type(right) == "table" and type(right.SetFontObject) == "function" then
		right:SetFontObject(font)
	end
end

local function AddLeft(tooltip, text, rgb)
	tooltip:AddLine(text, rgb[1], rgb[2], rgb[3], false)
	StyleAdded(tooltip, GameFontNormal)
end

local function AddPair(tooltip, left, right, leftRgb, rightRgb, font)
	tooltip:AddDoubleLine(left, right, leftRgb[1], leftRgb[2], leftRgb[3], rightRgb[1], rightRgb[2], rightRgb[3])
	StyleAdded(tooltip, font or GameFontNormal)
end

local function LiveSlot(bag, slot)
	if type(bag) ~= "number" or type(slot) ~= "number" then
		return nil
	end
	local loc
	if ItemLocation ~= nil and type(ItemLocation.CreateFromBagAndSlot) == "function" then
		loc = SafeCall(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
	end
	if type(loc) ~= "table" then
		loc = { bagID = bag, slotIndex = slot }
	end
	local exists = HuckIdentity.StoreValue(SafeCall(C_Item and C_Item.DoesItemExist, loc))
	if exists == false then
		return nil
	end
	local link = HuckIdentity.StoreValue(SafeCall(C_Item and C_Item.GetItemLink, loc))
	local bound = HuckIdentity.StoreValue(SafeCall(C_Item and C_Item.IsBound, loc))
	local itemId = ItemIdFromLink(link)
	if C_Container ~= nil then
		if link == nil and type(C_Container.GetContainerItemLink) == "function" then
			link = HuckIdentity.StoreValue(SafeCall(C_Container.GetContainerItemLink, bag, slot))
			if itemId == nil then
				itemId = ItemIdFromLink(link)
			end
		end
		if (bound == nil or itemId == nil or link == nil) and type(C_Container.GetContainerItemInfo) == "function" then
			local info = SafeCall(C_Container.GetContainerItemInfo, bag, slot)
			if type(info) == "table" and HuckIdentity.CanAccessTable(info) then
				if bound == nil then
					bound = HuckIdentity.StoreValue(info.isBound)
				end
				if itemId == nil then
					itemId = HuckIdentity.StoreValue(info.itemID)
				end
				if link == nil then
					link = HuckIdentity.StoreValue(info.hyperlink)
					if itemId == nil then
						itemId = ItemIdFromLink(link)
					end
				end
			end
		end
	end
	if type(itemId) ~= "number" then
		return nil
	end
	return {
		link = link,
		itemId = itemId,
		bound = bound,
		location = LocationOfBag(bag),
	}
end

local function BagSlotFromInfo(info)
	if type(info) ~= "table" or not HuckIdentity.CanAccessTable(info) then
		return nil, false
	end
	if info.excludeLines ~= nil then
		local exclude = HuckIdentity.StoreValue(info.excludeLines)
		if exclude ~= false then
			return nil, true
		end
	end
	local getterName = HuckIdentity.StoreValue(info.getterName)
	if type(getterName) ~= "string" then
		return nil, false
	end
	local mapped = getterName
	if string.sub(mapped, 1, 3) == "Get" then
		mapped = "Set" .. string.sub(mapped, 4)
	end
	if mapped ~= "SetBagItem" then
		return nil, true
	end
	local args = info.getterArgs
	if not HuckIdentity.CanAccessTable(args) then
		return nil, true
	end
	local bag = HuckIdentity.StoreValue(args[1])
	local slot = HuckIdentity.StoreValue(args[2])
	if type(bag) ~= "number" or type(slot) ~= "number" then
		return nil, true
	end
	return { bag = bag, slot = slot }, false
end

local function ContainerBagFromParent(parent)
	if type(parent) ~= "table" then
		return nil
	end
	local name
	if type(parent.GetName) == "function" then
		name = HuckIdentity.StoreValue(SafeCall(parent.GetName, parent))
	end
	if type(name) ~= "string" then
		return nil
	end
	if name ~= "ContainerFrameCombinedBags" and string.match(name, "^ContainerFrame%d+$") == nil then
		return nil
	end
	if type(parent.GetID) ~= "function" then
		return nil
	end
	return HuckIdentity.StoreValue(SafeCall(parent.GetID, parent))
end

local function BagSlotFromOwner(tooltip)
	if type(tooltip) ~= "table" or type(tooltip.GetOwner) ~= "function" then
		return nil
	end
	local owner = SafeCall(tooltip.GetOwner, tooltip)
	if type(owner) ~= "table" then
		return nil
	end
	local slot
	if type(owner.GetID) == "function" then
		slot = HuckIdentity.StoreValue(SafeCall(owner.GetID, owner))
	end
	local bag
	if type(owner.GetBagID) == "function" then
		bag = HuckIdentity.StoreValue(SafeCall(owner.GetBagID, owner))
	end
	if type(bag) ~= "number" then
		bag = HuckIdentity.StoreValue(owner.bagID)
	end
	if type(bag) ~= "number" and type(owner.GetParent) == "function" then
		bag = ContainerBagFromParent(SafeCall(owner.GetParent, owner))
	end
	if type(bag) ~= "number" or type(slot) ~= "number" then
		return nil
	end
	return { bag = bag, slot = slot }
end

local function EvidenceFromTooltip(tooltip, data)
	if type(tooltip) ~= "table" then
		return nil
	end
	if not TooltipAllowed(tooltip) then
		return nil
	end
	local evidence, rejected = BagSlotFromInfo(data)
	if rejected == true then
		return nil
	end
	if evidence ~= nil then
		return evidence
	end
	evidence, rejected = BagSlotFromInfo(tooltip.info)
	if rejected == true then
		return nil
	end
	if evidence ~= nil then
		return evidence
	end
	evidence, rejected = BagSlotFromInfo(tooltip.processingInfo)
	if rejected == true then
		return nil
	end
	if evidence ~= nil then
		return evidence
	end
	evidence = lastSlot[tooltip]
	if evidence == nil then
		evidence = BagSlotFromOwner(tooltip)
	end
	if type(evidence) ~= "table" or type(evidence.bag) ~= "number" or type(evidence.slot) ~= "number" then
		return nil
	end
	return evidence
end

local function FindAdviceRow(itemId, location, bound)
	if type(HuckAdvice) ~= "table" or type(HuckAdvice.lastModel) ~= "table" then
		return nil
	end
	local items = HuckAdvice.lastModel.items
	if type(items) ~= "table" then
		return nil
	end
	local key = DecisionKey(itemId, location, bound)
	local loose
	local looseCount = 0
	local i = 1
	while i <= #items do
		local row = items[i]
		if type(row) == "table" and type(row.itemId) == "number" and type(row.location) == "string" then
			if bound ~= nil and DecisionKey(row.itemId, row.location, row.bound) == key then
				return row
			end
			if row.itemId == itemId and row.location == location then
				looseCount = looseCount + 1
				loose = row
			end
		end
		i = i + 1
	end
	if bound == nil and looseCount == 1 then
		return loose
	end
	return nil
end

local function IsolatedShots()
	return HuckShots ~= nil and (HuckShots.IsDemo() == true or HuckShots.IsRunning() == true)
end

local function RecordProbe(miss, evidence, live, row)
	lastProbe = {
		miss = miss or "none",
		evidence = evidence,
		live = live,
		advice = row,
	}
	return row
end

local function Lookup(tooltip, data)
	if IsolatedShots() then
		return RecordProbe("isolated", nil, nil, nil)
	end
	local evidence = EvidenceFromTooltip(tooltip, data)
	if evidence == nil then
		return RecordProbe("evidence", nil, nil, nil)
	end
	local live = LiveSlot(evidence.bag, evidence.slot)
	if live == nil or type(live.itemId) ~= "number" or live.location == nil then
		return RecordProbe("slot", evidence, live, nil)
	end
	if type(HuckAdvice) == "table" and type(HuckAdvice.lastModel) ~= "table" and type(HuckAdvice.EnsureModel) == "function" then
		HuckAdvice.EnsureModel()
	end
	local row = FindAdviceRow(live.itemId, live.location, live.bound)
	if row == nil then
		return RecordProbe("advice", evidence, live, nil)
	end
	return RecordProbe("none", evidence, live, row)
end

local function ProbeFlag(value)
	if value == nil then
		return "nil"
	end
	return "ok"
end

local function DebugLine(probe)
	if type(probe) ~= "table" then
		return "Huck tooltip: no lookup this session"
	end
	local bound = "unknown"
	if type(probe.live) == "table" then
		bound = BindKey(probe.live.bound)
	end
	return "Huck tooltip: miss=" .. tostring(probe.miss)
		.. " evidence=" .. ProbeFlag(probe.evidence)
		.. " slot=" .. ProbeFlag(probe.live ~= nil and probe.live.itemId or nil)
		.. " bound=" .. bound
		.. " advice=" .. ProbeFlag(probe.advice)
end

local function Debug()
	pcall(print, DebugLine(lastProbe))
end

local function Paint(tooltip, block)
	local divider = DIVIDER_MARK .. WhiteStrip(1, 200, DIVIDER_TINT) .. "|r"
	AddLeft(tooltip, divider, WHITE)
	local headerLeft = "|T" .. HuckTooltip.ICON .. ":14:14:0:0|t " .. HuckTooltip.HEADER_MARK
	local headerRight = "|cff" .. block.pill.hex .. "[ " .. block.pill.text .. " ]|r"
	AddPair(tooltip, headerLeft, headerRight, HUCK_GOLD, block.pill.rgb, GameFontNormal)
	local money = CoinString(block.ahCopper)
	if type(money) == "string" then
		AddPair(tooltip, HuckTooltip.AH_LABEL, money, WHITE, WHITE, GameFontNormal)
	end
	if type(block.runner) == "table" then
		local bar = WhiteStrip(BAR_H, BAR_W, BAR_TINT)
		local right = "|cff" .. block.pill.hex .. block.runner.text .. "|r"
		AddPair(tooltip, bar, right, TRACK_RGB, block.pill.rgb, GameFontNormalSmall)
	end
	if tooltip.Show then
		tooltip:Show()
	end
	painted[tooltip] = true
end

local function OnItemTooltip(tooltip, data)
	if type(tooltip) ~= "table" or type(tooltip.AddLine) ~= "function" then
		return
	end
	if painted[tooltip] == true or HasHuckLine(tooltip) then
		return
	end
	local row = Lookup(tooltip, data)
	local block = BlockFromItem(row)
	if block == nil then
		return
	end
	Paint(tooltip, block)
end

local function HookSetBagItem(tooltip)
	if type(tooltip) ~= "table" or type(tooltip.SetBagItem) ~= "function" then
		return
	end
	if type(hooksecurefunc) ~= "function" then
		return
	end
	pcall(hooksecurefunc, tooltip, "SetBagItem", function(self, bag, slot)
		local storedBag = HuckIdentity.StoreValue(bag)
		local storedSlot = HuckIdentity.StoreValue(slot)
		if type(storedBag) == "number" and type(storedSlot) == "number" then
			lastSlot[self] = { bag = storedBag, slot = storedSlot }
		end
	end)
end

local function HookLifecycle(tooltip)
	if type(tooltip) ~= "table" or hooked[tooltip] == true then
		return
	end
	local function forget()
		StripHuckLines(tooltip)
	end
	if type(tooltip.HookScript) == "function" then
		pcall(tooltip.HookScript, tooltip, "OnTooltipCleared", forget)
		pcall(tooltip.HookScript, tooltip, "OnHide", forget)
	end
	HookSetBagItem(tooltip)
	hooked[tooltip] = true
end

local function RegisterFallback(tooltip)
	if type(tooltip) ~= "table" or type(tooltip.HookScript) ~= "function" then
		return
	end
	pcall(tooltip.HookScript, tooltip, "OnTooltipSetItem", OnItemTooltip)
end

local function Register()
	HookLifecycle(GameTooltip)
	HookLifecycle(ItemRefTooltip)
	local processor = TooltipDataProcessor
	if type(processor) == "table" and type(processor.AddTooltipPostCall) == "function" then
		local itemType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
		if itemType ~= nil then
			processor.AddTooltipPostCall(itemType, OnItemTooltip)
			return
		end
	end
	RegisterFallback(GameTooltip)
	RegisterFallback(ItemRefTooltip)
end

HuckTooltip = {
	ICON = ICON,
	AH_LABEL = AH_LABEL,
	HEADER_MARK = HEADER_MARK,
	BlockFromItem = BlockFromItem,
	Debug = Debug,
}

Register()
