local source = debug.getinfo(1, "S").source
if source:sub(1, 1) == "@" then
	source = source:sub(2)
end
local tests_dir = source:match("^(.*)/") or "."

local SUITE_ORDER = {
	"capture",
	"probe",
	"telemetry",
	"ledger",
	"ledger_fuzz",
	"advice",
	"dashboard",
	"layout",
	"themes",
}

local function split_csv(value, out)
	for part in string.gmatch(value, "[^,]+") do
		local trimmed = string.match(part, "^%s*(.-)%s*$")
		if trimmed ~= "" then
			out[trimmed] = true
		end
	end
end

local function print_usage()
	io.stderr:write(
		"Usage: lua5.1 tests/run.lua [--suite name[,name...]] [--filter substr] [--list]\n"
	)
end

local function parse_args(argv)
	local wanted_suites = nil
	local filter_pattern = nil
	local list_only = false
	local i = 1
	while argv and i <= #argv do
		local a = argv[i]
		if a == "--list" then
			list_only = true
			i = i + 1
		elseif a == "--help" or a == "-h" then
			print_usage()
			os.exit(0)
		elseif a == "--suite" then
			if type(argv[i + 1]) ~= "string" or argv[i + 1] == "" then
				io.stderr:write("error: --suite requires a value\n")
				print_usage()
				os.exit(1)
			end
			wanted_suites = wanted_suites or {}
			split_csv(argv[i + 1], wanted_suites)
			i = i + 2
		elseif string.sub(a, 1, 8) == "--suite=" then
			local val = string.sub(a, 9)
			if val == "" then
				io.stderr:write("error: --suite requires a value\n")
				print_usage()
				os.exit(1)
			end
			wanted_suites = wanted_suites or {}
			split_csv(val, wanted_suites)
			i = i + 1
		elseif a == "--filter" then
			if type(argv[i + 1]) ~= "string" or argv[i + 1] == "" then
				io.stderr:write("error: --filter requires a value\n")
				print_usage()
				os.exit(1)
			end
			filter_pattern = string.lower(argv[i + 1])
			i = i + 2
		elseif string.sub(a, 1, 9) == "--filter=" then
			local val = string.sub(a, 10)
			if val == "" then
				io.stderr:write("error: --filter requires a value\n")
				print_usage()
				os.exit(1)
			end
			filter_pattern = string.lower(val)
			i = i + 1
		else
			io.stderr:write("error: unknown option '" .. tostring(a) .. "'\n")
			print_usage()
			os.exit(1)
		end
	end
	return wanted_suites, filter_pattern, list_only
end

local wanted_suites, filter_pattern, list_only = parse_args(arg)

local known_suite = {}
for s = 1, #SUITE_ORDER do
	known_suite[SUITE_ORDER[s]] = true
end

if wanted_suites ~= nil then
	for name in pairs(wanted_suites) do
		if not known_suite[name] then
			io.stderr:write(
				"error: unknown suite '" .. name .. "' (known: " .. table.concat(SUITE_ORDER, ", ") .. ")\n"
			)
			os.exit(1)
		end
	end
end

local H = dofile(tests_dir .. "/lua/harness.lua")
local probe_present = H.read_file(H.root .. "/ForeverProbe/ForeverProbe.toc") ~= nil
for s = 1, #SUITE_ORDER do
	local suite_name = SUITE_ORDER[s]
	if suite_name ~= "probe" or probe_present then
		local loader = dofile(tests_dir .. "/lua/test_" .. suite_name .. ".lua")
		loader(H)
	end
end

local all_tests = H.tests()

if list_only then
	local counts = {}
	for i = 1, #all_tests do
		local entry = all_tests[i]
		counts[entry.suite] = (counts[entry.suite] or 0) + 1
	end
	for s = 1, #SUITE_ORDER do
		local suite_name = SUITE_ORDER[s]
		io.stdout:write(string.format("%-12s %d tests\n", suite_name, counts[suite_name] or 0))
	end
	os.exit(0)
end

local selected = {}
for i = 1, #all_tests do
	local entry = all_tests[i]
	local suite_ok = wanted_suites == nil or wanted_suites[entry.suite] == true
	local filter_ok = filter_pattern == nil
		or string.find(string.lower(entry.name), filter_pattern, 1, true) ~= nil
		or string.find(string.lower(entry.suite .. ":" .. entry.name), filter_pattern, 1, true) ~= nil
	if suite_ok and filter_ok then
		selected[#selected + 1] = entry
	end
end

if #selected == 0 then
	io.stderr:write("error: no tests matched selection\n")
	os.exit(1)
end

for i = 1, #selected do
	local entry = selected[i]
	local ok, err = pcall(entry.fn)
	if not ok then
		H.check(false, entry.name .. " crashed: " .. tostring(err))
	end
end

local passed, failed = H.stats()
if failed > 0 then
	io.stdout:write(string.format("FAILED %d checks, passed %d\n", failed, passed))
	os.exit(1)
end
io.stdout:write(string.format("ok %d checks\n", passed))
