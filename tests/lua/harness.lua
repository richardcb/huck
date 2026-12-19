local source = debug.getinfo(1, "S").source
if source:sub(1, 1) == "@" then
	source = source:sub(2)
end
local lua_dir = source:match("^(.*)/") or "."
local tests_dir = lua_dir:match("^(.*)/") or "."
if tests_dir == lua_dir then
	tests_dir = "."
end
local root = tests_dir .. "/.."

local H = {
	tests_dir = tests_dir,
	root = root,
	addon_path = root .. "/Huck/Huck.lua",
	probe_path = root .. "/ForeverProbe/ForeverProbe.lua",
	api = dofile(tests_dir .. "/wow_api.lua"),
	passed = 0,
	failed = 0,
	_suites = {},
	_suite_order = {},
	_tests = {},
}

local api = H.api

-- Layout faults the self-check finds in each screenshot step, on the bundled demo data
-- and on the sparse default fixture. This is a ratchet: fix a fault and lower its number.
-- A number may never go up. Steps not listed must be clean.
H.LAYOUT_BASELINE = {
	["shots demo"] = {},
	["shots"] = {},
}

function H.register(suite_name, test_name, fn)
	if H._suites[suite_name] == nil then
		H._suites[suite_name] = true
		H._suite_order[#H._suite_order + 1] = suite_name
	end
	H._tests[#H._tests + 1] = { suite = suite_name, name = test_name, fn = fn }
end

function H.suites()
	return H._suite_order
end

function H.tests()
	return H._tests
end

function H.stats()
	return H.passed, H.failed
end

local function check(cond, message)
	if cond then
		H.passed = H.passed + 1
	else
		H.failed = H.failed + 1
		io.stderr:write("FAIL: " .. message .. "\n")
	end
end

local function read_file(path)
	local handle = io.open(path, "r")
	if not handle then
		return nil
	end
	local text = handle:read("*a")
	handle:close()
	return text
end

local function toc_lua_files(toc_path)
	local text = read_file(toc_path)
	if type(text) ~= "string" then
		error("missing toc: " .. tostring(toc_path))
	end
	local files = {}
	for line in string.gmatch(text, "[^\r\n]+") do
		if not string.match(line, "^%s*#") and not string.match(line, "^%s*$") then
			local name = string.match(line, "^%s*(%S+)")
			if name and string.match(name, "%.lua$") then
				files[#files + 1] = name
			end
		end
	end
	return files
end

local function load_lua_folder(folder, saved_global, before_load)
	_G[saved_global] = nil
	api.reset()
	if type(before_load) == "function" then
		before_load()
	end
	local toc_path = root .. "/" .. folder .. "/" .. folder .. ".toc"
	local files = toc_lua_files(toc_path)
	if #files == 0 then
		error("toc listed no lua files: " .. toc_path)
	end
	local i = 1
	while i <= #files do
		local path = root .. "/" .. folder .. "/" .. files[i]
		local ok, err = pcall(dofile, path)
		if not ok then
			error(folder .. " failed to load " .. files[i] .. ": " .. tostring(err))
		end
		i = i + 1
	end
end

local function load_addon()
	load_lua_folder("Huck", "HuckDB")
end

local function reload_addon()
	local db = HuckDB
	api.reload_lua_state()
	local files = toc_lua_files(root .. "/Huck/Huck.toc")
	local i = 1
	while i <= #files do
		local ok, err = pcall(dofile, root .. "/Huck/" .. files[i])
		if not ok then
			error("reload failed " .. files[i] .. ": " .. tostring(err))
		end
		i = i + 1
	end
	HuckDB = db
end

local function tel_db()
	if type(HuckDB) ~= "table" then
		return nil
	end
	return HuckDB.telemetry
end

local function tel_records()
	local telemetry = tel_db()
	if type(telemetry) ~= "table" or type(telemetry.records) ~= "table" then
		return {}
	end
	return telemetry.records
end

local function tel_role(role)
	local records = tel_records()
	local found
	local i = 1
	while i <= #records do
		if records[i].role == role then
			found = records[i]
		end
		i = i + 1
	end
	return found
end

local function load_probe()
	load_lua_folder("ForeverProbe", "ForeverProbeDB")
end

local function reload_probe()
	local db = ForeverProbeDB
	api.reload_lua_state()
	local files = toc_lua_files(root .. "/ForeverProbe/ForeverProbe.toc")
	local i = 1
	while i <= #files do
		local ok, err = pcall(dofile, root .. "/ForeverProbe/" .. files[i])
		if not ok then
			error("probe reload failed " .. files[i] .. ": " .. tostring(err))
		end
		i = i + 1
	end
	ForeverProbeDB = db
end

local function latest()
	if type(HuckDB) ~= "table" then
		return nil
	end
	return HuckDB.latest
end

local function selected_snapshot()
	if HuckCapture ~= nil and HuckCapture.Select ~= nil then
		local capture = HuckCapture.Select()
		if type(capture) == "table" and type(capture.snapshot) == "table" then
			return capture.snapshot
		end
	end
	return latest()
end

local function telemetry_snapshot_count()
	local records = tel_records()
	local n = 0
	local i = 1
	while i <= #records do
		if records[i].role == "snapshot" then
			n = n + 1
		end
		i = i + 1
	end
	return n
end

local function ledger_export_stamp()
	local snap = latest()
	if type(snap) ~= "table" then
		return nil
	end
	if type(snap.ledgerView) == "table" and type(snap.ledgerView.capturedAt) == "string" then
		return snap.ledgerView.capturedAt
	end
	if type(snap.ledger) == "table" and type(snap.ledger.capturedAt) == "string" then
		return snap.ledger.capturedAt
	end
	return snap.capturedAt
end

local function history_count()
	if type(HuckDB) ~= "table" or type(HuckDB.history) ~= "table" then
		return 0
	end
	return #HuckDB.history
end

local function has_item(items, itemId)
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

local function find_equip(items, slot)
	local i = 1
	while i <= #items do
		if items[i].slot == slot then
			return items[i]
		end
		i = i + 1
	end
	return nil
end

local function dense_len(list)
	if type(list) ~= "table" then
		return nil
	end
	local n = 0
	for key in pairs(list) do
		if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then
			return nil
		end
		n = n + 1
	end
	return n
end

local function check_dense(list, name)
	local n = dense_len(list)
	check(n ~= nil, name .. " has only integer keys")
	if n ~= nil then
		check(n == #list, name .. " is a dense 1..n list")
	end
end

local function group_named(groups, name)
	if type(groups) ~= "table" then
		return nil
	end
	local i = 1
	while i <= #groups do
		if groups[i].displayName == name then
			return groups[i]
		end
		i = i + 1
	end
	return nil
end

local function rep_named(reps, name)
	local i = 1
	while i <= #reps do
		if reps[i].name == name then
			return reps[i]
		end
		i = i + 1
	end
	return nil
end

local function matching_bank_cache(overrides)
	local cache = {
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
			},
		},
		bagSlotCounts = { purchasedTab1 = { bag = 6, numSlots = 4 } },
		purchasedTabIDs = { 6 },
		cachedAt = "2001-01-01T00:00:00Z",
		cachedServerTime = 2,
	}
	if type(overrides) == "table" then
		for key, value in pairs(overrides) do
			cache[key] = value
		end
	end
	return cache
end

local function open_bank()
	api.canViewBank = true
	api.fire("BANKFRAME_OPENED")
end

local function close_bank()
	api.fire("BANKFRAME_CLOSED")
	api.canViewBank = false
end

local function find_price(items, itemId)
	if type(items) ~= "table" then
		return nil
	end
	local i = 1
	while i <= #items do
		if items[i].itemId == itemId then
			return items[i]
		end
		i = i + 1
	end
	return nil
end

local function recipe_named(items, name)
	if type(items) ~= "table" then
		return nil
	end
	local i = 1
	while i <= #items do
		if items[i].name == name then
			return items[i]
		end
		i = i + 1
	end
	return nil
end

local function click(frame, button)
	local handler = frame and frame.scripts and frame.scripts.OnClick
	if type(handler) == "function" then
		handler(frame, button or "LeftButton")
	end
end

local function is_ascii(text)
	return type(text) == "string" and string.find(text, "[\128-\255]") == nil
end

local function pct_value(text)
	if type(text) ~= "string" then
		return nil
	end
	return tonumber(string.match(text, "^(%-?%d+)%%$"))
end

local function validated_yield_table()
	local described = HuckDisenchantTable.Describe()
	return {
		schemaVersion = HuckDisenchantTable.SCHEMA_VERSION,
		tableVersion = HuckDisenchantTable.TABLE_VERSION,
		client = described.client,
		provenance = { source = "fixture", status = "validated" },
		eligibility = described.eligibility,
		skillBands = described.skillBands,
		yieldBands = {
			{
				quality = 2,
				classId = 4,
				itemLevelMin = 1,
				itemLevelMax = 20,
				status = "validated",
				outcomes = {
					{ itemId = 10940, min = 1, max = 2, chance = 0.75 },
					{ itemId = 10938, min = 1, max = 1, chance = 0.20 },
					{ itemId = 10978, min = 1, max = 1, chance = 0.05 },
				},
			},
		},
		rulesets = { pvp = true },
	}
end

local function find_ledger_source(sources, key)
	if type(sources) ~= "table" then
		return nil
	end
	local i = 1
	while i <= #sources do
		if sources[i].key == key then
			return sources[i]
		end
		i = i + 1
	end
	return nil
end

local function install_ledger_contract(records, flags)
	flags = flags or {}
	if type(HuckDB) ~= "table" then
		HuckDB = {}
	end
	if type(HuckDB.latest) ~= "table" then
		HuckDB.latest = {
			schemaVersion = 1,
			addon = "Huck",
			addonVersion = "1.0.0",
			trigger = "slash",
			character = {
				name = UnitName("player"),
				realm = GetRealmName(),
				normalizedRealm = GetNormalizedRealmName(),
			},
		}
	end
	local observed = flags.observedDeltaCopper
	if observed == nil then
		observed = 0
		local i = 1
		while i <= #records do
			if type(records[i].copper) == "number" then
				observed = observed + records[i].copper
			end
			i = i + 1
		end
	end
	local attributed = flags.attributedCopper
	local unknown = flags.unknownCopper
	if attributed == nil or unknown == nil then
		attributed = 0
		unknown = 0
		local i = 1
		while i <= #records do
			if type(records[i].copper) == "number" then
				if records[i].source == "unknown" then
					unknown = unknown + records[i].copper
				else
					attributed = attributed + records[i].copper
				end
			end
			i = i + 1
		end
	end
	HuckDB.latest.ledger = {
		schemaVersion = 1,
		observedDeltaCopper = observed,
		attributedCopper = attributed,
		unknownCopper = unknown,
		complete = flags.complete ~= false and flags.gap ~= true,
		truncated = flags.truncated == true,
		gap = flags.gap == true,
		records = records,
	}
	if flags.complete == false then
		HuckDB.latest.ledger.complete = false
	end
	return HuckDB.latest.ledger
end

local function find_named_row(rows, getter, name)
	local i = 1
	while i <= #rows do
		local row = rows[i]
		local parent = row.parent or row.frame
		if parent ~= nil and parent:IsShown() ~= false then
			local fs = getter(row)
			if fs ~= nil and fs.GetText and fs:GetText() == name then
				return row
			end
		end
		i = i + 1
	end
	return nil
end

local function same_rgb(got, want)
	return type(got) == "table" and type(want) == "table" and got[1] == want[1] and got[2] == want[2] and got[3] == want[3]
end

local function find_advice(items, itemId, location)
	if type(items) ~= "table" then
		return nil
	end
	local i = 1
	while i <= #items do
		local row = items[i]
		if row.itemId == itemId and (location == nil or row.location == location) then
			return row
		end
		i = i + 1
	end
	return nil
end

local function advice_reason(row, needle)
	if type(row) ~= "table" or type(row.reasons) ~= "table" then
		return false
	end
	local i = 1
	while i <= #row.reasons do
		if type(row.reasons[i]) == "string" and string.find(row.reasons[i], needle, 1, true) ~= nil then
			return true
		end
		i = i + 1
	end
	return false
end

local function listing_opts(extra)
	extra = extra or {}
	if extra.cutPercent == nil then
		extra.cutPercent = 5
	end
	if extra.depositCopper == nil and extra.deposits == nil then
		extra.depositCopper = 0
	end
	return extra
end

local function sell_opts(sellValues, extra)
	extra = listing_opts(extra)
	extra.sellValues = sellValues
	return extra
end

local function advice_snapshot(extraItems, extraPrices)
	local items = extraItems or {}
	local prices = extraPrices or {}
	local snap = {
		schemaVersion = 1,
		addon = "Huck",
		addonVersion = "1.0.0",
		capturedAt = "2026-11-17T06:00:00Z",
		serverTime = 1700000000,
		trigger = "slash",
		client = { version = "1.60.1", interface = 16001, ruleset = "pvp" },
		character = { name = "Richard", realm = "Everlook" },
		bags = { items = items },
		bank = { items = {} },
		equipment = {},
		prices = { items = prices, cachedServerTime = 1700000000 },
		priceCoverage = { priced = #prices, cap = 250, providerPresent = true },
		skills = { { skillId = 333, name = "Enchanting", rank = 100, maxRank = 150 } },
	}
	return snap
end

local function material_prices()
	return {
		{ itemId = 10940, unitPrice = 80, age = 1 },
		{ itemId = 10938, unitPrice = 1000, age = 1 },
		{ itemId = 10978, unitPrice = 1000, age = 1 },
	}
end

local function drive_shots()
	local guard = 0
	local ranges = {}
	local lastShots = api.screenshotCount
	while HuckShots.IsRunning() == true and guard < 200 do
		if api.screenshotCount > lastShots then
			ranges[#ranges + 1] = HuckOverview.chartRange
			lastShots = api.screenshotCount
		end
		guard = guard + 1
		if api.step() ~= true then
			break
		end
	end
	if api.screenshotCount > lastShots then
		ranges[#ranges + 1] = HuckOverview.chartRange
	end
	return guard, ranges
end

local function ledger_contains(value, needle)
	if type(value) == "string" then
		return string.find(value, needle, 1, true) ~= nil
	end
	if type(value) == "table" then
		local k, v = next(value)
		while k ~= nil do
			if ledger_contains(k, needle) or ledger_contains(v, needle) then
				return true
			end
			k, v = next(value, k)
		end
	end
	return false
end

local function ledger_gain(delta)
	api.money = (api.money or 0) + delta
	api.fire("PLAYER_MONEY")
end

local function ledger_enter(initial, reloading)
	api.fire("PLAYER_ENTERING_WORLD", initial == true, reloading == true)
end

H.check = check
H.read_file = read_file
H.toc_lua_files = toc_lua_files
H.load_lua_folder = load_lua_folder
H.load_addon = load_addon
H.reload_addon = reload_addon
H.tel_db = tel_db
H.tel_records = tel_records
H.tel_role = tel_role
H.load_probe = load_probe
H.reload_probe = reload_probe
H.latest = latest
H.selected_snapshot = selected_snapshot
H.telemetry_snapshot_count = telemetry_snapshot_count
H.ledger_export_stamp = ledger_export_stamp
H.history_count = history_count
H.has_item = has_item
H.find_equip = find_equip
H.dense_len = dense_len
H.check_dense = check_dense
H.group_named = group_named
H.rep_named = rep_named
H.matching_bank_cache = matching_bank_cache
H.open_bank = open_bank
H.close_bank = close_bank
H.find_price = find_price
H.recipe_named = recipe_named
H.click = click
H.is_ascii = is_ascii
H.pct_value = pct_value
H.validated_yield_table = validated_yield_table
H.find_ledger_source = find_ledger_source
H.install_ledger_contract = install_ledger_contract
H.find_named_row = find_named_row
H.same_rgb = same_rgb
H.find_advice = find_advice
H.advice_reason = advice_reason
H.listing_opts = listing_opts
H.sell_opts = sell_opts
H.advice_snapshot = advice_snapshot
H.material_prices = material_prices
H.drive_shots = drive_shots
H.ledger_contains = ledger_contains
H.ledger_gain = ledger_gain
H.ledger_enter = ledger_enter
return H
