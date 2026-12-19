return function(H)
	local api = H.api
	local root = H.root
	local check = H.check
	local load_addon = H.load_addon
	local reload_addon = H.reload_addon

	local CORE_CHUNKS = {
		assert(loadfile(root .. "/Huck/Identity.lua")),
		assert(loadfile(root .. "/Huck/Telemetry.lua")),
		assert(loadfile(root .. "/Huck/LedgerCapture.lua")),
		assert(loadfile(root .. "/Huck/JournalatorBridge.lua")),
	}

	local VALID_JOURNALATOR_SOURCES = {
		flight = true,
		training = true,
		repair = true,
		purchase = true,
		vendor_sale = true,
	}

	local CHARS = {
		A = { name = "TestAlpha", realm = "Test Realm A", normalizedRealm = "TestRealmA", unitRealm = "Test Realm A" },
		B = { name = "TestBeta", realm = "Test Realm B", normalizedRealm = "TestRealmB", unitRealm = "Test Realm B" },
	}

	local CLIENT = {
		version = "1.16.0",
		build = "60000",
		interface = 11600,
		projectId = 2,
	}

	local LOCATION = { zone = "Elwynn Forest", subzone = "Goldshire", uiMapId = 1429 }

	local function make_rng(seed)
		local state = seed
		return function(n)
			state = (state * 1103515245 + 12345) % 2147483648
			if n ~= nil then
				return state % n
			end
			return state
		end
	end

	local function make_char_table(spec, money)
		return {
			name = spec.name,
			realm = spec.realm,
			normalizedRealm = spec.normalizedRealm,
			unitRealm = spec.unitRealm,
			money = money,
			level = 20,
		}
	end

	local function set_api_char(spec, money, serverTime)
		api.name = spec.name
		api.realm = spec.realm
		api.normalizedRealm = spec.normalizedRealm
		api.unitRealm = spec.unitRealm
		api.money = money
		if serverTime ~= nil then
			api.serverTime = serverTime
		end
	end

	local function boot_core(logs, savedDb, isReload, spec, money, serverTime)
		if isReload then
			api.reload_lua_state()
		else
			HuckDB = nil
			api.reset()
		end
		set_api_char(spec, money, serverTime)
		local i = 1
		while i <= #CORE_CHUNKS do
			CORE_CHUNKS[i]()
			i = i + 1
		end
		if savedDb ~= nil then
			HuckDB = savedDb
		end
		if logs ~= nil then
			api.install_journalator_api({ logs = logs, statistics = false })
		else
			Journalator = nil
		end
	end

	local function build_empty_logs()
		return {
			Taxis = {},
			TrainingCosts = {},
			VendorRepairs = {},
			Vendoring = {},
		}
	end

	local function append_log(logs, section, copper, atTime, spec, vendorType)
		local list = logs[section]
		local src = { character = spec.name, realm = spec.normalizedRealm }
		if vendorType ~= nil then
			list[#list + 1] = {
				vendorType = vendorType,
				unitPrice = copper,
				count = 1,
				time = atTime,
				source = src,
			}
		else
			list[#list + 1] = {
				money = copper,
				time = atTime,
				source = src,
			}
		end
	end

	H.register("ledger_fuzz", "seeded_500_trace_reload_reconciliation_fuzzer", function()
		local baseSeed = 20261216
		local rng = make_rng(baseSeed)
		local traceFailures = {}
		local coverage = { cleanUpgraded = 0, deferredReloads = 0, charSwitches = 0, trapDeltas = 0 }

		local function fail(traceIdx, stepIdx, reason)
			traceFailures[#traceFailures + 1] =
				string.format("trace=%d step=%d seed=%d: %s", traceIdx, stepIdx, baseSeed, reason)
		end

		local SPEND_POOL = {
			{ section = "Taxis", source = "flight" },
			{ section = "TrainingCosts", source = "training" },
			{ section = "VendorRepairs", source = "repair" },
			{ section = "Vendoring", source = "purchase", vendorType = "purchase" },
		}

		local trace = 1
		while trace <= 500 do
			local logs = build_empty_logs()
			local curKey = "A"
			local curSpec = CHARS.A
			local moneyByChar = { A = 5000000, B = 5000000 }
			local now = 1700000000 + trace * 1000
			local seq = 0

			-- Per-trace tracking sets for exact oracle invariants:
			-- * trapAmounts: logged ONLY pre-reload -> NEVER attributed after reload.
			-- * otherAmounts: logged ONLY for Character B -> NEVER attributes Character A deltas (and vice versa).
			-- * ambigAmounts: logged in two conflicting sections -> ALWAYS stays unknown.
			-- * cleanBudgets[key][signedCopper]: max post-reload unambiguous Journalator entries for (key, signedCopper).
			local trapAmounts = {}
			local otherAmountsForA = {}
			local ambigAmounts = {}
			local cleanBudgets = { A = {}, B = {} }
			local logsTemporarilyHidden = false

			boot_core(logs, nil, false, curSpec, moneyByChar[curKey], now)
			local initChar = make_char_table(curSpec, moneyByChar[curKey])
			HuckTelemetry.OnEntering(true, false, initChar, CLIENT, LOCATION)
			api.fire("PLAYER_ENTERING_WORLD", true, false)
			api.flush()

			local function snapshot_rows(exportTbl)
				local copy = {}
				local list = exportTbl.records or {}
				local ri = 1
				while ri <= #list do
					local r = list[ri]
					copy[ri] = {
						id = r.id,
						copper = r.copper,
						source = r.source,
						confidence = r.confidence,
					}
					ri = ri + 1
				end
				return copy
			end

			local function assert_state(stepIdx)
				if curKey ~= "A" then
					return
				end
				local charTbl = make_char_table(curSpec, moneyByChar[curKey])
				local firstUpgraded = HuckLedgerCapture.ReconcileUnknownWithJournalator(charTbl, CLIENT, { forExport = true })
				coverage.cleanUpgraded = coverage.cleanUpgraded + firstUpgraded
				local beforeExp = HuckLedgerCapture.Export(charTbl, CLIENT)
				local beforeRows = snapshot_rows(beforeExp)

				-- Cash conservation invariant
				if beforeExp.gap ~= true then
					if beforeExp.observedDeltaCopper ~= beforeExp.attributedCopper + beforeExp.unknownCopper then
						fail(trace, stepIdx, "cash conservation violated before second reconcile")
						return
					end
					if beforeExp.complete ~= true then
						fail(trace, stepIdx, "export complete ~= true without gap")
						return
					end
				end

				-- Idempotence invariant
				local secondUpgraded = HuckLedgerCapture.ReconcileUnknownWithJournalator(charTbl, CLIENT, { forExport = true })
				if secondUpgraded ~= 0 then
					fail(trace, stepIdx, "second consecutive reconcile upgraded " .. tostring(secondUpgraded) .. " rows")
					return
				end
				local afterExp = HuckLedgerCapture.Export(charTbl, CLIENT)
				local afterRows = snapshot_rows(afterExp)

				-- Attribution-only invariant (observed totals and row count/copper stay immutable across reconcile)
				if afterExp.observedDeltaCopper ~= beforeExp.observedDeltaCopper then
					fail(trace, stepIdx, "reconcile altered observedDeltaCopper")
					return
				end
				if #afterRows ~= #beforeRows then
					fail(trace, stepIdx, "reconcile altered record count")
					return
				end
				if afterExp.gap ~= true then
					if afterExp.observedDeltaCopper ~= afterExp.attributedCopper + afterExp.unknownCopper then
						fail(trace, stepIdx, "cash conservation violated after reconcile")
						return
					end
				end

				local seenAttributedByClean = {}
				local i = 1
				while i <= #afterRows do
					local b = beforeRows[i]
					local a = afterRows[i]
					if a.copper ~= b.copper then
						fail(trace, stepIdx, "reconcile altered row copper")
						return
					end
					if b.source ~= "unknown" then
						if a.source ~= b.source or a.confidence ~= b.confidence then
							fail(trace, stepIdx, "reconcile altered already-attributed row")
							return
						end
					elseif a.source ~= "unknown" then
						if VALID_JOURNALATOR_SOURCES[a.source] ~= true or a.confidence ~= "medium" then
							fail(trace, stepIdx, "invalid upgraded source/confidence: " .. tostring(a.source))
							return
						end
					end

					if a.source ~= "unknown" then
						if trapAmounts[a.copper] == true then
							fail(trace, stepIdx, "pre-reload Journalator trap leaked after reload for copper " .. tostring(a.copper))
							return
						end
						if otherAmountsForA[a.copper] == true then
							fail(trace, stepIdx, "other-character Journalator log crossed character isolation for copper " .. tostring(a.copper))
							return
						end
						if ambigAmounts[a.copper] == true then
							fail(trace, stepIdx, "ambiguous multi-section Journalator entry was wrongly attributed for copper " .. tostring(a.copper))
							return
						end
						if cleanBudgets.A[a.copper] ~= nil then
							seenAttributedByClean[a.copper] = (seenAttributedByClean[a.copper] or 0) + 1
						end
					end
					i = i + 1
				end

				for copper, count in pairs(seenAttributedByClean) do
					if count > cleanBudgets.A[copper] then
						fail(
							trace,
							stepIdx,
							string.format(
								"double consumption for copper %d: attributed=%d > budget=%d",
								copper,
								count,
								cleanBudgets.A[copper]
							)
						)
						return
					end
				end
			end

			local function fire_money_delta(deltaCopper, dt)
				now = now + (dt or 0)
				moneyByChar[curKey] = moneyByChar[curKey] + deltaCopper
				set_api_char(curSpec, moneyByChar[curKey], now)
				local charTbl = make_char_table(curSpec, moneyByChar[curKey])
				HuckTelemetry.OnMoney(charTbl, CLIENT, LOCATION)
				HuckLedgerCapture.OnMoney(charTbl, CLIENT)
				api.flush()
			end

			local steps = 10 + rng(7)
			local step = 1
			while step <= steps and #traceFailures < 10 do
				seq = seq + 1
				local op = rng(9)

				if op == 0 then
					-- Clean spend or gain + matching Journalator entry (logged either before or after delta)
					local isGain = rng(3) == 0
					local mag = 400000 + seq * 10
					local signed = isGain and mag or -mag
					local specChoice = SPEND_POOL[1 + rng(#SPEND_POOL)]
					local offset = rng(6) - 1
					if rng(2) == 0 then
						if isGain then
							append_log(logs, "Vendoring", mag, now + offset, curSpec, "sell")
						else
							append_log(logs, specChoice.section, mag, now + offset, curSpec, specChoice.vendorType)
						end
						cleanBudgets[curKey][signed] = (cleanBudgets[curKey][signed] or 0) + 1
						fire_money_delta(signed, 1)
					else
						fire_money_delta(signed, 1)
						if isGain then
							append_log(logs, "Vendoring", mag, now + offset, curSpec, "sell")
						else
							append_log(logs, specChoice.section, mag, now + offset, curSpec, specChoice.vendorType)
						end
						cleanBudgets[curKey][signed] = (cleanBudgets[curKey][signed] or 0) + 1
					end
				elseif op == 1 then
					-- Duplicate-amount burst: dupCount unknown deltas vs fewer/equal Journalator entries
					local mag = 450000 + seq * 10
					local signed = -mag
					local dupCount = 2 + rng(2) -- 2 or 3
					local logCount = 1 + rng(2) -- 1 or 2
					if logCount > dupCount then
						logCount = dupCount
					end
					local specChoice = SPEND_POOL[1 + rng(#SPEND_POOL)]
					local li = 1
					while li <= logCount do
						append_log(logs, specChoice.section, mag, now + li, curSpec, specChoice.vendorType)
						cleanBudgets[curKey][signed] = (cleanBudgets[curKey][signed] or 0) + 1
						li = li + 1
					end
					local di = 1
					while di <= dupCount do
						fire_money_delta(signed, 1)
						di = di + 1
					end
				elseif op == 2 then
					-- Ambiguous multi-section entries for same copper amount -> must remain unknown
					local mag = 300000 + seq * 2 + 1
					if curKey == "A" then
						ambigAmounts[-mag] = true
					end
					append_log(logs, "Taxis", mag, now + 1, curSpec, nil)
					append_log(logs, "VendorRepairs", mag, now + 1, curSpec, nil)
					fire_money_delta(-mag, 1)
				elseif op == 3 then
					-- Other-character isolation test: log for B with copper used by A's unknown delta
					local mag = 200000 + seq * 2 + 1
					local otherSpec = curKey == "A" and CHARS.B or CHARS.A
					if curKey == "A" then
						otherAmountsForA[-mag] = true
					end
					append_log(logs, "VendorRepairs", mag, now + 1, otherSpec, nil)
					fire_money_delta(-mag, 1)
				elseif op == 4 or op == 5 then
					-- Pre-reload Journalator trap + /reload (op=4 readable identity, op=5 unreadable identity)
					local mag = 100000 + seq * 2 + 1
					local signed = -mag
					if curKey == "A" then
						trapAmounts[signed] = true
					end
					local specChoice = SPEND_POOL[1 + rng(#SPEND_POOL)]
					append_log(logs, specChoice.section, mag, now + 1, curSpec, specChoice.vendorType)

					-- Advance only 2s across reload so the pre-reload log stays inside the +/- window!
					now = now + 2
					HuckLedgerCapture.Flush()
					local preChar = make_char_table(curSpec, moneyByChar[curKey])
					HuckTelemetry.OnLogout(true, preChar, CLIENT, LOCATION)

					local savedDb = HuckDB
					local logsDuringReload = logsTemporarilyHidden and nil or logs
					if op == 5 then
						coverage.deferredReloads = coverage.deferredReloads + 1
						-- Unreadable identity during PLAYER_ENTERING_WORLD(_, true) -> arms pendingReloadSnapshot
						local nilSpec = { name = nil, realm = nil, normalizedRealm = nil, unitRealm = nil }
						boot_core(logsDuringReload, savedDb, true, nilSpec, moneyByChar[curKey], now)
						api.fire("PLAYER_ENTERING_WORLD", false, true)
						-- Even if a delta occurs immediately before identity restores, pre-reload trap must never match
						set_api_char(curSpec, moneyByChar[curKey], now)
						local postChar = make_char_table(curSpec, moneyByChar[curKey])
						HuckTelemetry.OnEntering(false, true, postChar, CLIENT, LOCATION)
					else
						boot_core(logsDuringReload, savedDb, true, curSpec, moneyByChar[curKey], now)
						local postChar = make_char_table(curSpec, moneyByChar[curKey])
						HuckTelemetry.OnEntering(false, true, postChar, CLIENT, LOCATION)
						api.fire("PLAYER_ENTERING_WORLD", false, true)
					end
					api.flush()
					-- Post-reload unknown delta matching the exact pre-reload trap copper amount -> MUST stay unknown
					if curKey == "A" then
						coverage.trapDeltas = coverage.trapDeltas + 1
					end
					fire_money_delta(signed, 1)
				elseif op == 6 then
					coverage.charSwitches = coverage.charSwitches + 1
					-- Character switch (A <-> B) resets Journalator session cutoff cleanly
					curKey = curKey == "A" and "B" or "A"
					curSpec = CHARS[curKey]
					now = now + 5
					set_api_char(curSpec, moneyByChar[curKey], now)
					local switchChar = make_char_table(curSpec, moneyByChar[curKey])
					HuckTelemetry.OnEntering(true, false, switchChar, CLIENT, LOCATION)
					api.fire("PLAYER_ENTERING_WORLD", true, false)
					api.flush()
				elseif op == 7 then
					-- Toggle delayed Journalator availability + fire journalator_logs_updated
					if logsTemporarilyHidden then
						logsTemporarilyHidden = false
						api.install_journalator_api({ logs = logs, statistics = false })
						HuckJournalator.WatchLogsUpdated()
						api.fire_journalator_logs_updated()
					else
						-- Temporarily simulate secret server time or throwing Journalator
						local savedSecret = _G.issecretvalue
						local badTime = now + 1
						_G.issecretvalue = function(v)
							return v == badTime
						end
						now = badTime
						fire_money_delta(-(500000 + seq * 10), 0)
						_G.issecretvalue = savedSecret
					end
				else
					-- Reconcile pass check + Auctionator log-update trigger
					api.fire_journalator_logs_updated()
				end

				assert_state(step)
				step = step + 1
			end
			trace = trace + 1
		end

		check(#traceFailures == 0, "500-trace Ledger+Journalator fuzzer passed with zero invariant violations")
		check(
			coverage.cleanUpgraded >= 200
				and coverage.deferredReloads >= 100
				and coverage.charSwitches >= 100
				and coverage.trapDeltas >= 100,
			string.format(
				"500-trace fuzzer exercised clean=%d deferred=%d switches=%d traps=%d",
				coverage.cleanUpgraded,
				coverage.deferredReloads,
				coverage.charSwitches,
				coverage.trapDeltas
			)
		)
		if #traceFailures > 0 then
			local fi = 1
			while fi <= #traceFailures do
				check(false, "fuzz failure: " .. traceFailures[fi])
				fi = fi + 1
			end
		end
	end)

	H.register("ledger_fuzz", "full_addon_reload_reconciliation_parity", function()
		H.load_lua_folder("Huck", "HuckDB", function()
			api.name = CHARS.A.name
			api.realm = CHARS.A.realm
			api.normalizedRealm = CHARS.A.normalizedRealm
			api.unitRealm = CHARS.A.unitRealm
			api.money = 100000
			api.serverTime = 1700500000
			api.install_auctionator()
		end)

		local logs = {
			Taxis = {
				{ money = 777, time = api.serverTime, source = { character = CHARS.A.name, realm = CHARS.A.normalizedRealm } },
			},
			TrainingCosts = {},
			VendorRepairs = {},
			Vendoring = {},
		}
		api.install_journalator_api({ logs = logs, statistics = false })
		api.fire("PLAYER_ENTERING_WORLD", true, false)
		api.flush()

		-- Simulate /reload while identity is initially nil, then restored before post-reload delta
		api.slash()
		api.fire("PLAYER_LOGOUT")
		api.name = nil
		reload_addon()
		api.install_auctionator()
		api.install_journalator_api({ logs = logs, statistics = false })
		api.serverTime = 1700500002
		api.fire("PLAYER_ENTERING_WORLD", false, true)
		api.flush()

		api.name = CHARS.A.name
		api.money = 100000 - 777
		api.serverTime = 1700500003
		api.fire("PLAYER_MONEY")
		api.flush()

		check(HuckLedgerCapture.ReconcileUnknownWithJournalator() == 0, "full addon: pre-reload log stays cut off even after deferred identity reload")
		local exp1 = HuckLedgerCapture.Export()
		check(exp1.unknownCopper == -777 and exp1.attributedCopper == 0, "full addon: pre-reload copper never attributes post-reload delta")

		-- Now a genuine post-reload log arrives and upgrades once cleanly
		api.money = api.money - 888
		api.serverTime = 1700500010
		api.fire("PLAYER_MONEY")
		api.flush()
		logs.VendorRepairs[#logs.VendorRepairs + 1] = {
			money = 888,
			time = api.serverTime + 1,
			source = { character = CHARS.A.name, realm = CHARS.A.normalizedRealm },
		}
		check(HuckLedgerCapture.ReconcileUnknownWithJournalator() == 1, "full addon: genuine post-reload log reconciles exactly once")
		check(HuckLedgerCapture.ReconcileUnknownWithJournalator() == 0, "full addon: second reconcile is idempotent")
		local exp2 = HuckLedgerCapture.Export()
		check(exp2.observedDeltaCopper == -(777 + 888), "full addon: observedDeltaCopper conserved")
		check(exp2.attributedCopper == -888 and exp2.unknownCopper == -777, "full addon: attributed + unknown equals observed")
	end)
end
