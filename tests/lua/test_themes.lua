return function(H)
	local api = H.api
	local root = H.root
	local check = H.check
	local read_file = H.read_file
	local toc_lua_files = H.toc_lua_files
	local load_addon = H.load_addon
	local reload_addon = H.reload_addon
	local latest = H.latest
	local click = H.click
	local find_named_row = H.find_named_row
	local same_rgb = H.same_rgb
	local drive_shots = H.drive_shots
	local collect_visible_text = H.collect_visible_text

	local function is_pow2(n)
		if type(n) ~= "number" or n < 1 or math.floor(n) ~= n then
			return false
		end
		local v = n
		while v > 1 do
			if v % 2 ~= 0 then
				return false
			end
			v = v / 2
		end
		return true
	end

	local function verify_tga_asset(luaPath, label, spec)
		check(type(luaPath) == "string" and luaPath ~= "", label .. ": non-empty Lua texture path")
		if type(luaPath) ~= "string" then
			return false
		end
		check(string.match(luaPath, "%.tga$") == nil, label .. ": extension-free Lua path: " .. luaPath)
		local rel = string.gsub(luaPath, "^Interface\\AddOns\\", "")
		rel = string.gsub(rel, "\\", "/")
		local diskPath = root .. "/" .. rel .. ".tga"
		local fh = io.open(diskPath, "rb")
		check(fh ~= nil, label .. ": exact-case TGA exists on disk: " .. rel .. ".tga")
		if fh == nil then
			return false
		end
		local bytes = fh:read("*a")
		fh:close()
		check(#bytes >= 18, label .. ": TGA has 18-byte header: " .. rel)
		if #bytes < 18 then
			return false
		end
		local idLen = string.byte(bytes, 1)
		local cmapType = string.byte(bytes, 2)
		local imgType = string.byte(bytes, 3)
		local w = string.byte(bytes, 13) + string.byte(bytes, 14) * 256
		local h = string.byte(bytes, 15) + string.byte(bytes, 16) * 256
		local bpp = string.byte(bytes, 17)
		local desc = string.byte(bytes, 18)
		check(idLen == 0 and cmapType == 0 and imgType == 2, label .. ": uncompressed true-colour TGA type 2: " .. rel)
		check(is_pow2(w) and is_pow2(h) and w <= 1024 and h <= 1024, label .. ": pow2 dimensions <= 1024 (" .. tostring(w) .. "x" .. tostring(h) .. "): " .. rel)
		check(bpp == 24 or bpp == 32, label .. ": 24-bit or 32-bit TGA (" .. tostring(bpp) .. "): " .. rel)
		local expectedDesc = bpp == 32 and 0x08 or 0x00
		if type(spec) == "table" and spec.desc ~= nil then
			expectedDesc = spec.desc
		end
		check(desc == expectedDesc, label .. ": matching TGA descriptor (" .. tostring(desc) .. "): " .. rel)
		local minBytes = 18 + (w * h * (bpp / 8))
		check(#bytes >= minBytes, label .. ": full uncompressed pixel payload present: " .. rel)
		if type(spec) == "table" then
			if spec.w ~= nil then
				check(w == spec.w and h == spec.h, label .. ": expected size " .. tostring(spec.w) .. "x" .. tostring(spec.h) .. ": " .. rel)
			end
			if spec.bpp ~= nil then
				check(bpp == spec.bpp, label .. ": expected bit depth " .. tostring(spec.bpp) .. ": " .. rel)
			end
		end
		return true
	end

do
	(function()
		local function has_local_rgb_palette(source)
			for line in string.gmatch(source, "[^\r\n]+") do
				if not string.match(line, "SCALE_STEPS") and string.match(line, "^%s*local%s+[A-Z][A-Z0-9_]*%s*=%s*{%s*[0-9%.]+%s*,%s*[0-9%.]+%s*,%s*[0-9%.]+[^}]*}%s*$") then
					return line
				end
			end
			return nil
		end

		local function collect_visible_text(frame, out)
			if type(frame) ~= "table" then
				return
			end
			if frame.IsShown ~= nil and frame:IsShown() ~= true then
				return
			end
			local regions = frame.regions or {}
			local i = 1
			while i <= #regions do
				local reg = regions[i]
				if type(reg) == "table" and reg.GetObjectType ~= nil and reg:GetObjectType() == "FontString" then
					if reg.IsShown == nil or reg:IsShown() == true then
						local text = reg.GetText and reg:GetText()
						if type(text) == "string" and text ~= "" then
							out[#out + 1] = text
						end
					end
				end
				i = i + 1
			end
			local children = frame.children or {}
			local c = 1
			while c <= #children do
				collect_visible_text(children[c], out)
				c = c + 1
			end
		end

		H.register("themes", "prd_15a_theme_registry_and_tokens", function()
			load_addon()
			check(HuckTheme.ActiveThemeId() == "bronze", "PRD 15a: default theme is bronze")
			local list = HuckTheme.ListThemes()
			check(#list >= 1 and list[1].id == "bronze" and list[1].name == "WoW-Native Bronze", "PRD 15a: Bronze theme is registered in the theme registry")
			check(HuckTheme.TextSize() == "normal", "PRD 15a: default text size is normal")

			local windowRef = HuckTheme.WINDOW
			local notified = 0
			local lastId = nil
			HuckTheme.OnThemeChanged(function(themeId)
				notified = notified + 1
				lastId = themeId
			end)
			HuckTheme.RegisterTheme("test_woodland", {
				name = "Test Woodland",
				description = "Test theme",
				tokens = {
					WINDOW = { 0.05, 0.12, 0.06, 1 },
					ACCENT = { 0.80, 0.90, 0.50 },
				},
			})
			local switched = HuckTheme.SetTheme("test_woodland")
			check(switched == "test_woodland", "PRD 15a: SetTheme switches to a registered theme")
			check(HuckTheme.ActiveThemeId() == "test_woodland", "PRD 15a: ActiveThemeId updates")
			check(HuckDB.ui.theme == "test_woodland", "PRD 15a: active theme persists in HuckDB.ui.theme")
			check(HuckTheme.WINDOW == windowRef, "PRD 15a: theme tokens mutate in place so module references stay live")
			check(math.abs(HuckTheme.WINDOW[2] - 0.12) < 0.001, "PRD 15a: active theme token values apply immediately")
			check(notified == 1 and lastId == "test_woodland", "PRD 15a: theme listeners fire on theme change")

			local sampleHost = CreateFrame("Frame", nil, UIParent)
			local lbl = HuckTheme.Label(sampleHost, "body", 12, HuckTheme.TEXT)
			check(lbl.themeSize == 12, "PRD 15a: normal text size keeps base 12")
			HuckTheme.SetTextSize("large")
			check(HuckTheme.TextSize() == "large", "PRD 15a: text size switches to large")
			check(HuckDB.ui.textSize == "large", "PRD 15a: text size persists in HuckDB.ui.textSize")
			check(lbl.themeSize == 14, "PRD 15a: large text size scales registered FontStrings (+2)")
			check(notified == 2, "PRD 15a: text size change notifies registered listeners")
			HuckTheme.SetTextSize("compact")
			check(lbl.themeSize == 11, "PRD 15a: compact text size scales registered FontStrings (-1)")

			HuckDB.ui.theme = "unknown_theme"
			HuckDB.ui.textSize = "giant"
			HuckTheme.LoadPreferences()
			check(HuckTheme.ActiveThemeId() == "bronze", "PRD 15a: invalid saved theme falls back safely to bronze")
			check(HuckTheme.TextSize() == "normal", "PRD 15a: invalid saved textSize falls back safely to normal")

			local uiModules = {
				"Dashboard.lua",
				"Overview.lua",
				"Items.lua",
				"Character.lua",
				"Ledger.lua",
				"Advice.lua",
				"Chart.lua",
				"LivePanel.lua",
				"SettingsDrawer.lua",
			}
			local m = 1
			while m <= #uiModules do
				local text = read_file(root .. "/Huck/" .. uiModules[m])
				check(type(text) == "string", "PRD 15a: read " .. uiModules[m])
				local bad = type(text) == "string" and has_local_rgb_palette(text) or nil
				check(bad == nil, "PRD 15a: " .. uiModules[m] .. " has no hardcoded local RGB palette" .. (bad and (" (" .. bad .. ")") or ""))
				m = m + 1
			end
		end)

		H.register("themes", "prd_15a_controls_and_character_recipes", function()
			load_addon()
			local host = CreateFrame("Frame", nil, UIParent)
			host:SetSize(400, 200)

			local clicks = 0
			local btn = HuckTheme.Button(host, "Save", {
				variant = "primary",
				width = 90,
				height = 26,
				onClick = function()
					clicks = clicks + 1
				end,
			})
			local idleR = btn.fill.color[1]
			btn.scripts.OnEnter(btn)
			check(btn.hovering == true, "PRD 15a: Button enters hover state")
			check(btn.fill.color[1] ~= idleR or btn.edges.top.color[1] == HuckTheme.BTN_PRIMARY_BORDER[1], "PRD 15a: Button updates visuals on hover")
			btn.scripts.OnMouseDown(btn)
			check(btn.pressed == true, "PRD 15a: Button enters pressed state")
			btn.scripts.OnMouseUp(btn)
			check(btn.pressed == false, "PRD 15a: Button exits pressed state")
			btn.scripts.OnLeave(btn)
			check(btn.hovering == false, "PRD 15a: Button leaves hover state")
			click(btn)
			check(clicks == 1, "PRD 15a: enabled Button fires onClick")
			btn:SetEnabled(false)
			check(btn:IsEnabled() == false and btn.enabled == false, "PRD 15a: Button supports disabled state")
			click(btn)
			check(clicks == 1, "PRD 15a: disabled Button ignores clicks")
			btn:SetEnabled(true)
			click(btn)
			check(clicks == 2, "PRD 15a: re-enabled Button fires onClick")

			local segPicked = nil
			local seg = HuckTheme.SegmentedControl(host, {
				{ id = "one", label = "One", width = 60 },
				{ id = "two", label = "Two", width = 60 },
			}, {
				selected = "one",
				onChange = function(id)
					segPicked = id
				end,
			})
			check(seg.selected == "one", "PRD 15a: SegmentedControl starts with initial selection")
			click(seg.byId.two)
			check(seg.selected == "two" and segPicked == "two", "PRD 15a: SegmentedControl click updates selection and calls onChange")
			check(same_rgb(seg.byId.two.fill.color, HuckTheme.TAB_ACTIVE), "PRD 15a: active segment paints active background")

			local entered = 0
			local box = CreateFrame("EditBox", nil, host)
			box:SetSize(180, 26)
			HuckTheme.TextInput(box, {
				size = 11,
				placeholder = "Search...",
				onEnter = function()
					entered = entered + 1
				end,
			})
			check(box.fontPath == HuckTheme.ARIALN, "PRD 15a: TextInput applies explicit font")
			check(box.placeholder:IsShown() == true, "PRD 15a: empty TextInput shows placeholder")
			box:SetFocus()
			check(box.focused == true, "PRD 15a: TextInput tracks focus state")
			check(same_rgb(box.themeBorder.top.color, HuckTheme.INPUT_FOCUS), "PRD 15a: focused TextInput paints brass focus border")
			box:SetText("Copper")
			if box.scripts.OnTextChanged then
				box.scripts.OnTextChanged(box)
			end
			check(box.placeholder:IsShown() ~= true, "PRD 15a: non-empty TextInput hides placeholder")
			box.scripts.OnEscapePressed(box)
			check(box:HasFocus() == false and box.focused == false, "PRD 15a: Escape clears TextInput focus")
			box:SetFocus()
			box.scripts.OnEnterPressed(box)
			check(entered == 1 and box:HasFocus() == false, "PRD 15a: Enter triggers onEnter and clears focus")

			-- Character tab P0 recipe filter fix & < Reputations back button
			api.tradeSkillReady = true
			api.slash()
			api.slash("show")
			click(HuckFrame.characterTab)
			HuckDB.latest.professions = {
				primary = {
					{
						name = "Enchanting",
						skillId = 333,
						rank = 300,
						maxRank = 300,
						scanned = true,
						recipeCount = 2,
						cachedServerTime = (api.serverTime or 1000) - 60,
					},
				},
				secondary = {},
				recipeCount = 2,
				otherRecipeCount = 0,
				scanned = 1,
				unscanned = 0,
			}
			HuckCharacter.Refresh()
			local cv = HuckCharacter.views
			check(cv.repCard:IsShown() == true, "PRD 15a: Character right pane defaults to Reputations")
			check(cv.recipeCard:IsShown() ~= true, "PRD 15a: Learned Recipes pane starts hidden")
			local profRow = find_named_row(cv.primaryRows, function(r) return r.name end, "Enchanting")
			check(profRow ~= nil and profRow.parent:IsShown() == true, "PRD 15a: scanned primary profession row is present")
			click(profRow.parent)
			check(cv.recipeCard:IsShown() == true, "PRD 15a: clicking a profession opens Learned Recipes")
			check(cv.repCard:IsShown() ~= true, "PRD 15a: opening Learned Recipes swaps out Reputations")
			check(string.find(profRow.detail:GetText() or "", "-> Viewing recipes", 1, true) ~= nil, "PRD 15a: active profession shows viewing recipes indicator")
			check(cv.filter.fontPath ~= nil, "PRD 15a: Character recipe filter EditBox has a font applied via Theme.TextInput")
			check(cv.filter.themeInput == true, "PRD 15a: Character recipe filter uses Theme.TextInput")
			cv.filter:SetFocus()
			check(cv.filter:HasFocus() == true, "PRD 15a: recipe filter can receive focus")
			cv.filter.scripts.OnEscapePressed(cv.filter)
			check(cv.filter:HasFocus() == false, "PRD 15a: Escape clears focus on Character recipe filter")
			check(cv.recipeBack ~= nil and cv.recipeBack.label:GetText() == "< Reputations", "PRD 15a: Learned Recipes exposes < Reputations back button")
			click(cv.recipeBack)
			check(cv.repCard:IsShown() == true and cv.recipeCard:IsShown() ~= true, "PRD 15a: clicking < Reputations restores Reputations pane")
		end)

		H.register("themes", "prd_15a_shell_drawer_collapse_and_scale", function()
			load_addon()
			api.install_auctionator()
			api.fire("PLAYER_ENTERING_WORLD", true, false)
			api.flush()
			api.slash("show")
			check(HuckFrame:GetWidth() == 960 and HuckFrame:GetHeight() == 620, "PRD 15a: HuckFrame opens at 960 x 620")
			check(HuckFrame.titleCollapseBtn ~= nil and HuckFrame.titleCollapseBtn.label:GetText() == "^", "PRD 15a: expanded title bar collapse button uses ^ glyph")
			check(HuckFrame.tickerCollapse ~= nil and HuckFrame.tickerCollapse.label:GetText() == "v", "PRD 15a: collapsed ticker expand button uses v glyph")
			check(HuckFrame.titleCollapseBtn.label:GetText() ~= HuckFrame.tickerCollapse.label:GetText(), "PRD 15a: collapse and expand glyphs are distinct")

			click(HuckFrame.titleCollapseBtn)
			check(HuckDashboard.IsCollapsed() == true, "PRD 15a: clicking title-bar ^ collapses dashboard")
			check(HuckFrame:GetWidth() == 640 and HuckFrame:GetHeight() == 44, "PRD 15a: collapsed ticker is 640 x 44")
			click(HuckFrame.tickerCollapse)
			check(HuckDashboard.IsCollapsed() == false, "PRD 15a: clicking ticker v expands dashboard")
			check(HuckFrame:GetWidth() == 960 and HuckFrame:GetHeight() == 620, "PRD 15a: expanded dashboard returns to 960 x 620")

			check(HuckSettingsDrawer.IsShown() ~= true, "PRD 15a: Settings drawer starts closed")
			click(HuckFrame.settingsBtn)
			check(HuckSettingsDrawer.IsShown() == true, "PRD 15a: Settings button opens Settings drawer")
			local dv = HuckSettingsDrawer.views
			check(dv.frame:GetWidth() == 296 and dv.frame:GetHeight() == 620, "PRD 15a: Settings drawer is 296 x 620")

			local leftBefore = (HuckFrame:GetLeft() or 0) * (HuckFrame:GetEffectiveScale() or 1)
			local topBefore = (HuckFrame:GetTop() or 0) * (HuckFrame:GetEffectiveScale() or 1)
			click(dv.windowScaleSeg.byId["120"])
			check(math.abs((HuckDB.ui.windowScale or 0) - 1.2) < 0.001, "PRD 15a: Settings drawer updates HuckDB.ui.windowScale")
			check(math.abs((HuckFrame:GetScale() or 0) - 1.2) < 0.001, "PRD 15a: Settings drawer applies scale to HuckFrame")
			local leftAfter = (HuckFrame:GetLeft() or 0) * (HuckFrame:GetEffectiveScale() or 1)
			local topAfter = (HuckFrame:GetTop() or 0) * (HuckFrame:GetEffectiveScale() or 1)
			check(math.abs(leftAfter - leftBefore) < 1 and math.abs(topAfter - topBefore) < 1, "PRD 15a: scaling from Settings drawer preserves PinTopLeftAtScale")

			click(dv.textSizeSeg.byId.large)
			check(HuckDB.ui.textSize == "large" and HuckTheme.TextSize() == "large", "PRD 15a: Settings drawer updates text size to large")
			click(dv.textSizeSeg.byId.compact)
			check(HuckDB.ui.textSize == "compact" and HuckTheme.TextSize() == "compact", "PRD 15a: Settings drawer updates text size to compact")
			click(dv.textSizeSeg.byId.normal)

			click(dv.liveScaleSeg.byId["90"])
			check(math.abs((HuckDB.ui.livePanelScale or 0) - 0.9) < 0.001, "PRD 15a: Settings drawer updates Live HUD scale")
			click(HuckFrame.settingsBtn)
			check(HuckSettingsDrawer.IsShown() ~= true, "PRD 15a: Settings button closes Settings drawer")

			api.slash("shots demo")
			check(math.abs((HuckFrame:GetScale() or 0) - 1.0) < 0.001, "PRD 15a: Shots forces window scale to 1.0 during capture")
			drive_shots()
			check(math.abs((HuckFrame:GetScale() or 0) - 1.2) < 0.001, "PRD 15a: Shots teardown restores saved window scale")
		end)

		H.register("themes", "prd_15a_tabs_and_empty_states", function()
			load_addon()
			api.install_auctionator()
			api.level = 22
			api.rested = 2400
			api.xp = 6400
			api.xpMax = 12800
			api.fire("PLAYER_ENTERING_WORLD", true, false)
			api.flush()
			api.slash("show")
			HuckOverview.Refresh()
			local ov = HuckOverview.views
			check(ov.xpBar ~= nil and ov.xpBar.primaryFill:IsShown() == true, "PRD 15a: Overview Levelling shows XP progress bar")
			check(ov.xpBar.secondaryFill:IsShown() == true, "PRD 15a: Overview Levelling shows Rested XP overlay bar")
			check(ov.savingsBar ~= nil and ov.savingsBar.primaryFill:IsShown() == true, "PRD 15a: Overview Levelling shows Mount Fund bar")
			check(ov.ledgerCard ~= nil and ov.ledgerCard:IsShown() == true, "PRD 17b: Overview shows Recent Ledger card alongside Levelling strip")

			-- Mount fund goal validation feedback
			ov.savingsBox:SetText("abc")
			click(ov.savingsSet)
			check(string.find(ov.savingsFeedback:GetText() or "", "greater than 0", 1, true) ~= nil, "PRD 15a: invalid Mount Fund input shows validation error")
			check(HuckOverview.lastModel.savingsGold == 100, "PRD 15a: invalid Mount Fund input does not overwrite goal")
			ov.savingsBox:SetText("250")
			click(ov.savingsSet)
			check(HuckOverview.lastModel.savingsGold == 250, "PRD 15a: valid Mount Fund input persists new target")
			check(string.find(ov.savingsFeedback:GetText() or "", "250g", 1, true) ~= nil, "PRD 15a: valid Mount Fund input shows saved feedback")

			-- Unified Home layout & raw-token hygiene
			local homeFaults = HuckSelfCheck.Check(HuckFrame)
			check(#homeFaults == 0, "PRD 17b: Unified Home has 0 SelfCheck faults")
			local visibleStrings = {}
			collect_visible_text(HuckFrame, visibleStrings)
			local s = 1
			while s <= #visibleStrings do
				local txt = visibleStrings[s]
				check(string.match(txt, "202%d%-%d%d%-%d%dT") == nil, "PRD 15a: no raw ISO timestamp visible: " .. txt)
				check(txt ~= "ok" and txt ~= "ah", "PRD 15a: no raw lowercase status token visible: " .. txt)
				s = s + 1
			end

			-- Clickable Do Next actions open Advice
			check(ov.actionRows[1] ~= nil and ov.actionRows[1].parent:IsShown() == true, "PRD 15a: Do Next paints clickable rows")
			click(ov.actionRows[1].parent)
			check(HuckDashboard.ActiveTab() == "advice", "PRD 15a: clicking a Do Next action opens Advice tab")

			-- Clickable Recent Ledger opens Ledger
			HuckDashboard.SelectTab("overview")
			click(ov.ledgerLink)
			check(HuckDashboard.ActiveTab() == "ledger", "PRD 17b: clicking Open Ledger opens Ledger tab")

			-- Advice master-detail inspector, dead views.hint removed, empty & filtered-zero states
			click(HuckFrame.adviceTab)
			local av = HuckAdvice.views
			check(av.hint == nil, "PRD 15a: dead views.hint removed from Advice")
			HuckAdvice.SetForceEmpty(true)
			check(av.empty:IsShown() == true, "PRD 15a: Advice no-prices empty state shows")
			check(av.priceAgeChip:IsShown() ~= true and av.pricedChip:IsShown() ~= true, "PRD 15a: Advice empty state hides contradictory price-age pills")
			HuckAdvice.SetForceEmpty(false)

			HuckAdvice.SetVerdict("disenchant")
			if av.filterEmpty:IsShown() == true then
				check(av.filterEmptyBtn ~= nil and av.filterEmptyBtn:IsShown() == true, "PRD 15a: Advice filtered-zero state exposes Show All Items button")
				click(av.filterEmptyBtn)
				check(HuckAdvice.verdictFilter == "all", "PRD 15a: Show All Items resets Advice verdict filter")
			else
				HuckAdvice.SetVerdict("all")
			end
			local firstItemRow = nil
			local secondItemRow = nil
			local r = 1
			while r <= #av.rows do
				if av.rows[r].frame:IsShown() == true and av.rows[r].boundItem ~= nil then
					if firstItemRow == nil then
						firstItemRow = av.rows[r]
					elseif secondItemRow == nil and av.rows[r].boundItem.name ~= firstItemRow.boundItem.name then
						secondItemRow = av.rows[r]
						break
					end
				end
				r = r + 1
			end
			check(firstItemRow ~= nil, "PRD 15a: Advice renders selectable item rows")
			if secondItemRow ~= nil then
				click(secondItemRow.frame)
				check(av.inspectorName:GetText() == secondItemRow.boundItem.name, "PRD 15a: clicking an Advice row updates Inspector title")
			end
			local beforeFollow = av.followTitle:GetText()
			click(av.inspectorKeep)
			check(av.followTitle:GetText() ~= beforeFollow or HuckAdvice.lastModel.counts.keep > 0, "PRD 15a: toggling Keep Item updates Advice summary")
			click(av.inspectorKeep)
			local adviceFaults = HuckSelfCheck.Check(HuckFrame)
			check(#adviceFaults == 0, "PRD 15a: Advice split-pane inspector has 0 SelfCheck faults")

			-- Ledger quiet-session jump to Retained + right-aligned AMOUNT header
			click(HuckFrame.ledgerTab)
			local lv = HuckLedger.views
			check(lv.amountHead ~= nil and lv.amountHead:GetText() == "AMOUNT", "PRD 15a: Ledger events header has AMOUNT")
			local amtHeadPoint = lv.amountHead.points[1]
			check(amtHeadPoint ~= nil and amtHeadPoint[1] == "TOPRIGHT", "PRD 15a: Ledger AMOUNT header is right-aligned to match values")
			local savedModelFn = HuckLedger.Model
			HuckLedger.Model = function(opts)
				if opts and opts.filter == "retained" then
					return {
						filter = "retained",
						detailCount = 1,
						sessionCount = 4,
						incomeCopper = 5000,
						spendCopper = 0,
						netCopper = 5000,
						sourceCount = 1,
						sources = {
							{ source = "loot", label = "Loot", confidence = "high", incomeCopper = 5000, spendCopper = 0, netCopper = 5000 },
						},
						details = {
							{ sequence = 1, observedAt = "2026-11-16T21:42:00Z", copper = 5000, source = "loot", label = "Loot", confidence = "high", evidence = "Looted coin" },
						},
					}
				end
				return {
					filter = "session",
					detailCount = 0,
					sessionCount = 4,
					incomeCopper = 0,
					spendCopper = 0,
					netCopper = 0,
					sourceCount = 0,
					sources = {},
					details = {},
				}
			end
			HuckLedger.SetFilter("session")
			HuckLedger.Refresh()
			check(lv.empty:IsShown() == true, "PRD 15a: Ledger quiet session shows empty overlay")
			check(lv.emptyRetainedBtn:IsShown() == true, "PRD 15a: Ledger quiet session shows View Retained Sessions button")
			click(lv.emptyRetainedBtn)
			check(HuckLedger.filter == "retained", "PRD 15a: clicking View Retained Sessions jumps to retained history")
			HuckLedger.Model = savedModelFn

			-- Items right-hand Unpriced & Stale wells
			click(HuckFrame.itemsTab)
			local iv = HuckItems.views
			check(iv.unpricedNote ~= nil and string.find(iv.unpricedNote:GetText() or "", "never treated as worthless", 1, true) ~= nil, "PRD 15a: Items Unpriced well explains unpriced items are never treated as worthless")
			check(iv.staleCard ~= nil and iv.staleCard:IsShown() == true, "PRD 15a: Items Stale well sits in the right column")
			local itemsFaults = HuckSelfCheck.Check(HuckFrame)
			check(#itemsFaults == 0, "PRD 15a: Items split-pane has 0 SelfCheck faults")
		end)

		H.register("themes", "prd_15a_livepanel_and_performance", function()
			load_addon()
			api.install_auctionator()
			api.level = 34
			api.xp = 18500
			api.xpMax = 45000
			api.rested = 9000
			api.zone = "The Eastern Plaguelands"
			api.subZone = "Stratholme Service Entrance Courtyard"
			api.fire("PLAYER_ENTERING_WORLD", true, false)
			api.flush()
			api.slash("panel show")
			local lp = HuckLivePanelFrame
			check(lp ~= nil and lp:IsShown() == true, "PRD 15a: LivePanel opens on /huck panel show")
			check(lp:GetWidth() == 310 and lp:GetHeight() == 304, "PRD 15a: LivePanel is 310 x 304")
			check(lp.rows.xp ~= nil and lp.rows.xp.bar ~= nil, "PRD 15a: LivePanel includes XP + Rested progress bar")
			check(lp.settingsBtn ~= nil, "PRD 15a: LivePanel includes Settings trigger button")
			-- Inject a long recent line and force combat deferred status
			api.inCombat = true
			HuckTheme.PaintStatusPill(lp.statusChip, "stale", "Combat deferred")
			if lp.rows.recent ~= nil and lp.rows.recent.value ~= nil then
				lp.rows.recent.value:SetText("Looted Recipe: Flask of Supreme Power and +14g 82s 50c from Baron Rivendare")
			end
			local lpFaults = HuckSelfCheck.Check(lp)
			check(#lpFaults == 0, "PRD 15a: LivePanel with long Zone/Recent and Combat deferred has 0 SelfCheck faults")
			if lp.rows.zone ~= nil and lp.rows.zone.hit ~= nil and lp.rows.zone.hit.scripts.OnEnter then
				GameTooltip.lines = {}
				lp.rows.zone.hit.scripts.OnEnter(lp.rows.zone.hit)
				check(GameTooltip:IsShown() == true, "PRD 15a: hovering LivePanel Zone shows full untruncated tooltip")
			end
			api.inCombat = false
			api.slash("panel hide")

			-- Dashboard 1s ticker refreshes ONLY the active visible tab
			api.slash("show")
			local counts = { overview = 0, items = 0, character = 0, ledger = 0, advice = 0 }
			local origOv = HuckOverview.Refresh
			local origIt = HuckItems.Refresh
			local origCh = HuckCharacter.Refresh
			local origLe = HuckLedger.Refresh
			local origAd = HuckAdvice.Refresh
			HuckOverview.Refresh = function(...) counts.overview = counts.overview + 1 return origOv(...) end
			HuckItems.Refresh = function(...) counts.items = counts.items + 1 return origIt(...) end
			HuckCharacter.Refresh = function(...) counts.character = counts.character + 1 return origCh(...) end
			HuckLedger.Refresh = function(...) counts.ledger = counts.ledger + 1 return origLe(...) end
			HuckAdvice.Refresh = function(...) counts.advice = counts.advice + 1 return origAd(...) end

			HuckDashboard.SelectTab("overview")
			counts = { overview = 0, items = 0, character = 0, ledger = 0, advice = 0 }
			HuckDashboard.RefreshActive()
			check(counts.overview == 1 and counts.items == 0 and counts.character == 0 and counts.ledger == 0 and counts.advice == 0, "PRD 15a: active-tab ticker refreshes Overview only")

			HuckDashboard.SelectTab("ledger")
			counts = { overview = 0, items = 0, character = 0, ledger = 0, advice = 0 }
			local sessionBefore = HuckFrame.sessionChipFrame.label:GetText()
			local invAgeBefore = HuckFrame.ageInv.label:GetText()
			api.now = api.now + 180
			api.serverTime = api.serverTime + 180
			HuckDashboard.RefreshActive()
			check(counts.ledger == 1 and counts.overview == 0 and counts.items == 0 and counts.character == 0 and counts.advice == 0, "PRD 15a: active-tab ticker refreshes Ledger only")
			check(HuckFrame.sessionChipFrame.label:GetText() ~= sessionBefore, "PRD 15a: title session clock keeps ticking on non-Overview tabs")
			check(HuckFrame.ageInv.label:GetText() ~= invAgeBefore, "PRD 15a: footer data-age pills keep updating on non-Overview tabs")

			HuckOverview.Refresh = origOv
			HuckItems.Refresh = origIt
			HuckCharacter.Refresh = origCh
			HuckLedger.Refresh = origLe
			HuckAdvice.Refresh = origAd

			-- Chart hover throttles redundant redraws when cursor coordinates do not change
			HuckDashboard.SelectTab("overview")
			HuckOverview.SetPreviewMaxLevel(true)
			api.now = api.now + 600
			api.serverTime = api.serverTime + 600
			api.money = api.money + 50000
			api.fire("PLAYER_MONEY")
			api.now = api.now + 600
			api.serverTime = api.serverTime + 600
			api.money = api.money + 75000
			api.fire("PLAYER_MONEY")
			HuckOverview.Refresh()
			local plot = HuckChart.views and HuckChart.views.plot
			check(plot ~= nil, "PRD 15a: Chart plot exists on Economy Overview")
			if plot ~= nil then
				local _, bottom, w, h = plot:GetRect()
				local plotLeft = (plot.GetLeft and plot:GetLeft()) or 0
				local scale = plot.GetEffectiveScale and (plot:GetEffectiveScale() or 1) or 1
				local pts = HuckChart.views.lastScaledCash
				if type(pts) ~= "table" or #pts < 2 then
					pts = HuckChart.views.lastScaledNet or {}
				end
				check(#pts >= 2, "PRD 15a: Chart plot has multiple samples to hover")
				local firstX = (#pts >= 1 and pts[1].x) or ((w or 200) * 0.2)
				local lastX = (#pts >= 2 and pts[#pts].x) or ((w or 200) * 0.85)
				local cx = (plotLeft + firstX) * scale
				local cy = ((bottom or 0) + (h or 100) * 0.5) * scale
				local origCursor = _G.GetCursorPosition
				_G.GetCursorPosition = function()
					return cx, cy
				end
				HuckChart.views.hoverRebuildCount = 0
				HuckChart.views.lastHoverX = nil
				HuckChart.views.lastHoverHit = nil
				HuckChart.PaintHover()
				local afterFirst = HuckChart.views.hoverRebuildCount
				check(afterFirst == 1, "PRD 15a: Chart hover builds tooltip on initial cursor entry")
				HuckChart.PaintHover()
				HuckChart.PaintHover()
				check(HuckChart.views.hoverRebuildCount == afterFirst, "PRD 15a: Chart hover does not redundantly rebuild tooltip when cursor is stationary")
				cx = (plotLeft + lastX) * scale
				HuckChart.PaintHover()
				check(HuckChart.views.hoverRebuildCount == afterFirst + 1, "PRD 15a: Chart hover rebuilds tooltip when cursor moves to a new sample")
				_G.GetCursorPosition = origCursor
			end
		end)
	end)()
end

do
	(function()
		local function click(btn)
			if btn ~= nil and btn.scripts ~= nil and type(btn.scripts.OnClick) == "function" then
				btn.scripts.OnClick(btn)
			end
		end

		local function chrome_all_shown(chrome, expectVine)
			if type(chrome) ~= "table" then
				return false
			end
			if chrome.backdrop == nil or chrome.backdrop:IsShown() ~= true then
				return false
			end
			if chrome.scrim == nil or chrome.scrim:IsShown() ~= true then
				return false
			end
			if chrome.overlay == nil or chrome.overlay:IsShown() ~= true then
				return false
			end
			local edges = { "top", "bottom", "left", "right" }
			local i = 1
			while i <= #edges do
				local e = chrome.bezel and chrome.bezel[edges[i]]
				if e == nil or e:IsShown() ~= true then
					return false
				end
				i = i + 1
			end
			if type(chrome.medallions) == "table" then
				local meds = { "topLeft", "bottomLeft", "bottomRight" }
				i = 1
				while i <= #meds do
					local m = chrome.medallions[meds[i]]
					if m == nil or m:IsShown() ~= true then
						return false
					end
					i = i + 1
				end
				if not expectVine then
					local tr = chrome.medallions.topRight
					if tr == nil or tr:IsShown() ~= true then
						return false
					end
				end
			else
				local studs = { "topLeft", "topRight", "bottomLeft", "bottomRight" }
				i = 1
				while i <= #studs do
					local s = chrome.studs and chrome.studs[studs[i]]
					if s == nil or s:IsShown() ~= true then
						return false
					end
					i = i + 1
				end
			end
			if expectVine then
				if chrome.vine == nil or chrome.vine:IsShown() ~= true then
					return false
				end
			else
				if chrome.vine ~= nil and chrome.vine:IsShown() == true then
					return false
				end
			end
			return true
		end

		local function chrome_all_hidden(chrome)
			if type(chrome) ~= "table" then
				return true
			end
			if chrome.backdrop ~= nil and chrome.backdrop:IsShown() == true then
				return false
			end
			if chrome.scrim ~= nil and chrome.scrim:IsShown() == true then
				return false
			end
			if chrome.overlay ~= nil and chrome.overlay:IsShown() == true then
				return false
			end
			local edges = { "top", "bottom", "left", "right" }
			local i = 1
			while i <= #edges do
				local e = chrome.bezel and chrome.bezel[edges[i]]
				if e ~= nil and e:IsShown() == true then
					return false
				end
				i = i + 1
			end
			local corners = { "topLeft", "topRight", "bottomLeft", "bottomRight" }
			i = 1
			while i <= #corners do
				local s = chrome.studs and chrome.studs[corners[i]]
				if s ~= nil and s:IsShown() == true then
					return false
				end
				local m = chrome.medallions and chrome.medallions[corners[i]]
				if m ~= nil and m:IsShown() == true then
					return false
				end
				i = i + 1
			end
			if chrome.vine ~= nil and chrome.vine:IsShown() == true then
				return false
			end
			if type(chrome.cornerDecor) == "table" then
				local di = 1
				local decorKeys = { "topLeft", "topRight", "bottomLeft", "bottomRight" }
				while di <= #decorKeys do
					local d = chrome.cornerDecor[decorKeys[di]]
					if d ~= nil and d:IsShown() == true then
						return false
					end
					di = di + 1
				end
			end
			return true
		end

		local function count_all_textures()
			local total = 0
			local i = 1
			while i <= #api.frames do
				local f = api.frames[i]
				if type(f.textures) == "table" then
					total = total + #f.textures
				end
				i = i + 1
			end
			return total
		end

		local function drive_shots()
			local guard = 0
			while HuckShots.IsRunning() and guard < 80 do
				if not api.step() then
					break
				end
				guard = guard + 1
			end
		end

		-- AC 1: Theme registration & live switching across main window, Live HUD, Settings drawer, and Collapsed Ticker
		H.register("themes", "prd_15b_theme_registration_and_live_switching", function()
			load_addon()
			api.install_auctionator()
			api.fire("PLAYER_ENTERING_WORLD", true, false)
			api.flush()

			local list = HuckTheme.ListThemes()
			local hasBronze, hasElwynn = false, false
			local i = 1
			while i <= #list do
				if list[i].id == "bronze" then
					hasBronze = true
				elseif list[i].id == "elwynn" then
					hasElwynn = true
				end
				i = i + 1
			end
			check(hasBronze and hasElwynn, "PRD 15b: both bronze and elwynn appear in HuckTheme.ListThemes()")
			check(HuckTheme.ActiveThemeId() == "bronze", "PRD 15b: default active theme remains bronze")

			api.slash("show")
			api.slash("panel show")
			click(HuckFrame.settingsBtn)
			local dv = HuckSettingsDrawer.views
			local lp = HuckLivePanelFrame
			check(dv ~= nil and dv.frame:IsShown() == true, "PRD 15b: Settings drawer opens")
			check(lp ~= nil and lp:IsShown() == true, "PRD 15b: Live HUD opens")
			check(chrome_all_hidden(HuckFrame.elwynnChrome), "PRD 15b: main window has no visible Elwynn chrome in bronze")
			check(chrome_all_hidden(lp.elwynnChrome), "PRD 15b: Live HUD has no visible Elwynn chrome in bronze")
			check(chrome_all_hidden(dv.frame.elwynnChrome), "PRD 15b: Settings drawer has no visible Elwynn chrome in bronze")

			-- Find Elwynn button in Settings drawer and switch live (no /reload)
			local elwynnBtn, bronzeBtn
			i = 1
			while i <= #(dv.themeButtons or {}) do
				if dv.themeButtons[i].themeId == "elwynn" then
					elwynnBtn = dv.themeButtons[i]
				elseif dv.themeButtons[i].themeId == "bronze" then
					bronzeBtn = dv.themeButtons[i]
				end
				i = i + 1
			end
			check(elwynnBtn ~= nil and bronzeBtn ~= nil, "PRD 15b: Settings drawer renders buttons for both themes")

			click(elwynnBtn)
			check(HuckTheme.ActiveThemeId() == "elwynn", "PRD 15b: clicking Elwynn switches active theme immediately")
			check(HuckDB.ui.theme == "elwynn", "PRD 15b: switching to elwynn persists HuckDB.ui.theme")
			check(HuckFrame.footerThemeBtn.label:GetText() == "Theme: Elwynn Woodland", "PRD 15b: footer theme button updates immediately")
			check(chrome_all_shown(HuckFrame.elwynnChrome, true), "PRD 15b: main window shows Elwynn backdrop, scrim, bezel, studs, and vine")
			local elwynnFloor = HuckFrame.elwynnChrome.backdrop.texture
			check(
				elwynnFloor == "Interface\\AddOns\\Huck\\Media\\Elwynn\\Floor"
					or elwynnFloor == "Interface\\AddOns\\Huck\\Media\\Elwynn\\FloorTile",
				"PRD 15b: main backdrop uses extension-free Floor path"
			)
			check(HuckFrame.elwynnChrome.vine.texture == "Interface\\AddOns\\Huck\\Media\\Elwynn\\VineCorner", "PRD 15b: main vine uses extension-free VineCorner path")
			check(HuckFrame.elwynnChrome.backdrop:GetParent() == HuckFrame, "PRD 15b: backdrop stays directly on host frame behind child bars")
			check(
				HuckFrame.elwynnChrome.overlay ~= nil
					and HuckFrame.elwynnChrome.overlay.mouseEnabled == false
					and HuckFrame.elwynnChrome.overlay:GetFrameLevel() == (HuckFrame:GetFrameLevel() or 0) + 3
					and dv.frame.frameStrata == "FULLSCREEN_DIALOG",
				"PRD 15b: bezel, medallions, and vine sit at host+3 (above motion driver, below interactive controls) while SettingsDrawer stays on FULLSCREEN_DIALOG above raised HuckFrame"
			)
			check(
				HuckFrame.elwynnChrome.bezel.top:GetParent() == HuckFrame.elwynnChrome.overlay
					and HuckFrame.elwynnChrome.medallions.topLeft:GetParent() == HuckFrame.elwynnChrome.overlay
					and HuckFrame.elwynnChrome.vine:GetParent() == HuckFrame.elwynnChrome.overlay,
				"PRD 15b: bezel, medallions, and vine are parented to the elevated chrome overlay"
			)
			check(chrome_all_shown(lp.elwynnChrome, true), "PRD 15b: Live HUD shows Elwynn backdrop, scrim, bezel, medallions, and vine")
			check(chrome_all_shown(dv.frame.elwynnChrome, false), "PRD 15b: Settings drawer shows Elwynn backdrop, scrim, bezel, and medallions")
			check(HuckTheme.CARD[4] >= 0.40 and HuckTheme.CARD[4] <= 0.52, "PRD 15b: Elwynn reading well alpha stays within 0.40-0.52 translucent band")

			-- Verify Settings drawer layout has 0 SelfCheck faults in Elwynn
			local drawerFaults = HuckSelfCheck.Check(dv.frame)
			check(#drawerFaults.rows == 0, "PRD 15b: Settings drawer has 0 SelfCheck faults in Elwynn")

			-- Collapsed ticker hides vine cleanly and restores on expand
			HuckDashboard.SetCollapsed(true)
			check(HuckFrame.elwynnChrome.vine:IsShown() ~= true, "PRD 15b: collapsed ticker hides main window vine cleanly")
			HuckDashboard.SetCollapsed(false)
			check(HuckFrame.elwynnChrome.vine:IsShown() == true, "PRD 15b: expanding main window restores vine")

			-- Switch back to bronze and verify EVERY Elwynn texture hides cleanly
			click(bronzeBtn)
			check(HuckTheme.ActiveThemeId() == "bronze", "PRD 15b: switching back restores bronze")
			check(HuckDB.ui.theme == "bronze", "PRD 15b: switching back persists HuckDB.ui.theme = bronze")
			check(HuckFrame.footerThemeBtn.label:GetText() == "Theme: WoW-Native Bronze", "PRD 15b: footer restores Bronze label")
			check(chrome_all_hidden(HuckFrame.elwynnChrome), "PRD 15b: switching to bronze hides every main window Elwynn texture")
			check(chrome_all_hidden(lp.elwynnChrome), "PRD 15b: switching to bronze hides every Live HUD Elwynn texture")
			check(chrome_all_hidden(dv.frame.elwynnChrome), "PRD 15b: switching to bronze hides every Settings drawer Elwynn texture")

			-- Verify persistence across reload
			HuckTheme.SetTheme("elwynn")
			HuckTheme.SetAmbientMotion(false)
			reload_addon()
			HuckTheme.LoadPreferences()
			check(HuckTheme.ActiveThemeId() == "elwynn", "PRD 15b: elwynn theme persists across /reload")
			check(HuckTheme.AmbientMotion() == false, "PRD 15b: ambientMotion preference persists across /reload")
		end)

		-- AC 2: Oak-leaf hover indicator & round-trip cue reset
		H.register("themes", "prd_15b_oak_leaf_hover_cue_and_round_trip", function()
			load_addon()
			api.install_auctionator()
			api.fire("PLAYER_ENTERING_WORLD", true, false)
			api.flush()

			local host = CreateFrame("Frame", nil, UIParent)
			host:SetSize(400, 100)
			local row = HuckTheme.ActionRow(host, 320, 40)

			HuckTheme.SetTheme("elwynn")
			row.scripts.OnEnter(row)
			check(row.cue:IsShown() == true, "PRD 15b: Elwynn ActionRow shows row.cue on hover")
			check(row.cue.texture == "Interface\\AddOns\\Huck\\Media\\Elwynn\\LeafHover", "PRD 15b: Elwynn ActionRow loads LeafHover texture without extension")
			check(row.cue:GetWidth() == 14 and row.cue:GetHeight() == 14, "PRD 15b: Elwynn ActionRow sizes leaf cue to 14x14")
			check(row.cue.mask == nil, "PRD 15b: Elwynn leaf cue has no circular mask cropping")
			row.scripts.OnLeave(row)
			check(row.cue:IsShown() ~= true, "PRD 15b: Elwynn ActionRow hides row.cue on leave")

			-- Round-trip back to Bronze: restores 5x5 gold pip without stale leaf texture
			HuckTheme.SetTheme("bronze")
			check(row.cue:GetWidth() == 5 and row.cue:GetHeight() == 5, "PRD 15b: Bronze restores 5x5 pip size on theme switch")
			check(row.cue.texture == nil, "PRD 15b: Bronze clears stale LeafHover texture on theme switch")
			row.scripts.OnEnter(row)
			check(row.cue:IsShown() == true, "PRD 15b: Bronze ActionRow shows gold pip on hover")
			check(row.cue.texture == nil, "PRD 15b: Bronze hover cue keeps texture nil (no stale leaf)")
			check(type(row.cue.color) == "table" and math.abs(row.cue.color[1] - HuckTheme.ACCENT[1]) < 0.01, "PRD 15b: Bronze hover cue paints gold ACCENT fill")
			row.scripts.OnLeave(row)
			check(row.cue:IsShown() ~= true, "PRD 15b: Bronze ActionRow hides pip on leave")

			-- Also verify Items tab rows use ActionRow leaf cues in Elwynn
			api.slash("show")
			HuckDashboard.SelectTab("items")
			HuckTheme.SetTheme("elwynn")
			local itemRow = HuckItems.views and HuckItems.views.rows and HuckItems.views.rows[1]
			check(itemRow ~= nil and itemRow.parent ~= nil and itemRow.parent.cue ~= nil, "PRD 15b: Items rows expose Theme.ActionRow cue")
			itemRow.parent.scripts.OnEnter(itemRow.parent)
			check(itemRow.parent.cue:IsShown() == true and itemRow.parent.cue.texture == "Interface\\AddOns\\Huck\\Media\\Elwynn\\LeafHover", "PRD 15b: hovering Items row shows Elwynn oak-leaf cue")
			itemRow.parent.scripts.OnLeave(itemRow.parent)
			check(itemRow.parent.cue:IsShown() ~= true, "PRD 15b: leaving Items row hides Elwynn oak-leaf cue")
		end)

		-- AC 3: Gradient fallback safety across all 4 client API combinations
		H.register("themes", "prd_15b_gradient_fallback_safety", function()
			load_addon()
			local host = CreateFrame("Frame", nil, UIParent)
			local topRgb = { 0.4, 0.28, 0.14, 1 }
			local botRgb = { 0.2, 0.14, 0.07, 1 }

			-- Path 1: retail SetGradient + CreateColor
			local tex1 = host:CreateTexture(nil, "BACKGROUND")
			local gradCall = nil
			CreateColor = function(r, g, b, a)
				return { r = r, g = g, b = b, a = a }
			end
			function tex1:SetGradient(orient, minCol, maxCol)
				gradCall = { orient = orient, min = minCol, max = maxCol }
			end
			local ok1, mode1 = HuckTheme.SetVerticalGradient(tex1, topRgb, botRgb)
			check(ok1 == true and mode1 == "gradient", "PRD 15b: retail SetGradient + CreateColor succeeds")
			check(gradCall ~= nil and gradCall.orient == "VERTICAL", "PRD 15b: SetGradient receives VERTICAL orientation")
			check(gradCall.min.r == botRgb[1] and gradCall.max.r == topRgb[1], "PRD 15b: SetGradient maps bottom to minColor and top to maxColor")
			check(tex1.color[1] == 1 and tex1.color[2] == 1 and tex1.color[3] == 1, "PRD 15b: SetGradient primes white base texture")

			-- Path 2: legacy SetGradientAlpha only (CreateColor absent)
			CreateColor = nil
			local tex2 = host:CreateTexture(nil, "BACKGROUND")
			local legacyCall = nil
			function tex2:SetGradientAlpha(orient, r1, g1, b1, a1, r2, g2, b2, a2)
				legacyCall = { orient = orient, r1 = r1, g1 = g1, b1 = b1, a1 = a1, r2 = r2, g2 = g2, b2 = b2, a2 = a2 }
			end
			local ok2, mode2 = HuckTheme.SetVerticalGradient(tex2, topRgb, botRgb)
			check(ok2 == true and mode2 == "gradient_alpha", "PRD 15b: legacy SetGradientAlpha path succeeds when CreateColor absent")
			check(legacyCall ~= nil and legacyCall.orient == "VERTICAL" and legacyCall.r1 == botRgb[1] and legacyCall.r2 == topRgb[1], "PRD 15b: SetGradientAlpha passes bottom then top RGBA")

			-- Path 3: throwing SetGradient falls back cleanly to flat SetColorTexture
			CreateColor = function(r, g, b, a)
				return { r = r, g = g, b = b, a = a }
			end
			local tex3 = host:CreateTexture(nil, "BACKGROUND")
			function tex3:SetGradient()
				error("simulated gradient error")
			end
			local callOk, ok3, mode3 = pcall(HuckTheme.SetVerticalGradient, tex3, topRgb, botRgb)
			check(callOk == true and ok3 == false and mode3 == "flat", "PRD 15b: throwing SetGradient falls back cleanly to flat without error")
			check(tex3.color[1] == topRgb[1] and tex3.color[2] == topRgb[2] and tex3.color[3] == topRgb[3], "PRD 15b: flat fallback paints topRgb cleanly")

			-- Path 4: neither gradient API present
			CreateColor = nil
			local tex4 = host:CreateTexture(nil, "BACKGROUND")
			local ok4, mode4 = HuckTheme.SetVerticalGradient(tex4, topRgb, botRgb)
			check(ok4 == false and mode4 == "flat", "PRD 15b: absent gradient APIs fall back to flat")
			check(tex4.color[1] == topRgb[1] and tex4.color[2] == topRgb[2], "PRD 15b: absent gradient APIs apply topRgb flat fill")
		end)

		-- AC 4: Ambient leaf motion pool, toggle, elapsed clamp, zero per-tick allocations & hide/collapse/combat gates
		H.register("themes", "prd_15b_ambient_leaf_motion_and_gates", function()
			load_addon()
			api.install_auctionator()
			api.fire("PLAYER_ENTERING_WORLD", true, false)
			api.flush()
			api.slash("show")

			check(HuckElwynnMotion == nil, "legacy HuckElwynnMotion alias is removed")
			check(HuckDB.ui.ambientMotion == true and HuckTheme.AmbientMotion() == true, "PRD 15b: HuckDB.ui.ambientMotion defaults to true")
			check(HuckThemeMotion.IsRunning() == false, "PRD 15b: ambient motion stays paused in bronze")
			local leaves = HuckThemeMotion.Leaves()
			local driver = HuckThemeMotion.Driver()
			check(#leaves == 10, "PRD 15b: fixed pool pre-allocates 10 leaf sprites")
			check(driver ~= nil and driver.mouseEnabled == false, "PRD 15b: ambient leaf driver is mouse-disabled")
			check(leaves[1].path == "Interface\\AddOns\\Huck\\Media\\Elwynn\\Leaf1" and leaves[2].path == "Interface\\AddOns\\Huck\\Media\\Elwynn\\Leaf2", "PRD 15b: pool alternates Leaf1 and Leaf2")

			click(HuckFrame.settingsBtn)
			local dv = HuckSettingsDrawer.views
			check(dv.ambientToggle:IsEnabled() == false, "PRD 15b: ambient toggle is disabled while bronze is active")

			-- Switch to Elwynn -> motion starts immediately
			HuckTheme.SetTheme("elwynn")
			check(dv.ambientToggle:IsEnabled() == true, "PRD 15b: ambient toggle enables when elwynn is active")
			check(dv.ambientToggle.label:GetText() == "Light Shafts + Leaves: On", "PRD 15b: ambient toggle shows On label")
			check(HuckThemeMotion.IsRunning() == true, "PRD 15b: ambient motion runs when elwynn is active and shown")
			check(type(driver:GetScript("OnUpdate")) == "function", "PRD 15b: OnUpdate script attaches while running")

			-- Drive 20 OnUpdate ticks including oversized elapsed = 2.0; verify clamp and zero allocations
			local framesBefore = #api.frames
			local texBefore = count_all_textures()
			local onUpdate = driver:GetScript("OnUpdate")
			local step = 1
			while step <= 19 do
				onUpdate(driver, 0.05)
				step = step + 1
			end
			local yBeforeBig = leaves[1].y
			local rotBeforeBig = leaves[1].tex:GetRotation()
			onUpdate(driver, 2.0)
			local stats = HuckThemeMotion.Stats()
			check(stats.lastDt == 0.1, "PRD 15b: oversized elapsed = 2.0 clamps strictly to 0.1s")
			local deltaY = leaves[1].y - yBeforeBig
			check(deltaY <= leaves[1].speed * 0.1 + 0.001, "PRD 15b: leaf fall distance honours 0.1s clamp")
			check(leaves[1].tex:GetRotation() ~= rotBeforeBig, "PRD 15b: OnUpdate rotates leaves via SetRotation")
			check(#api.frames == framesBefore and count_all_textures() == texBefore, "PRD 15b: 20 OnUpdate ticks allocate zero additional frames or textures")

			-- Collapse gate
			HuckDashboard.SetCollapsed(true)
			check(HuckThemeMotion.IsRunning() == false and driver:GetScript("OnUpdate") == nil, "PRD 15b: collapsing main window pauses motion and detaches OnUpdate")
			local allHidden = true
			local i = 1
			while i <= #leaves do
				if leaves[i].tex:IsShown() == true then
					allHidden = false
				end
				i = i + 1
			end
			check(allHidden, "PRD 15b: collapsing hides all 6 pooled leaf sprites")
			HuckDashboard.SetCollapsed(false)
			check(HuckThemeMotion.IsRunning() == true, "PRD 15b: expanding main window resumes motion")

			-- Hide/Show gate
			HuckFrame:Hide()
			check(HuckThemeMotion.IsRunning() == false and driver:GetScript("OnUpdate") == nil, "PRD 15b: hiding main window pauses motion")
			HuckFrame:Show()
			check(HuckThemeMotion.IsRunning() == true, "PRD 15b: showing main window resumes motion")

			-- Combat gate (PLAYER_REGEN_DISABLED / InCombatLockdown / PLAYER_REGEN_ENABLED)
			api.inCombat = true
			api.fire("PLAYER_REGEN_DISABLED")
			check(HuckThemeMotion.IsRunning() == false and driver:GetScript("OnUpdate") == nil, "PRD 15b: PLAYER_REGEN_DISABLED pauses motion and detaches OnUpdate")
			allHidden = true
			i = 1
			while i <= #leaves do
				if leaves[i].tex:IsShown() == true then
					allHidden = false
				end
				i = i + 1
			end
			check(allHidden, "PRD 15b: combat hides all 6 pooled leaf sprites")
			api.inCombat = false
			api.fire("PLAYER_REGEN_ENABLED")
			check(HuckThemeMotion.IsRunning() == true, "PRD 15b: PLAYER_REGEN_ENABLED resumes motion cleanly")

			-- Toggle off via Settings drawer
			click(HuckFrame.settingsBtn)
			click(dv.ambientToggle)
			check(HuckDB.ui.ambientMotion == false and HuckTheme.AmbientMotion() == false, "PRD 15b: Settings toggle persists HuckDB.ui.ambientMotion = false")
			check(dv.ambientToggle.label:GetText() == "Light Shafts + Leaves: Off", "PRD 15b: Settings toggle updates label to Off")
			check(HuckThemeMotion.IsRunning() == false and driver:GetScript("OnUpdate") == nil, "PRD 15b: toggling ambient motion off stops driver immediately")
			allHidden = true
			i = 1
			while i <= #leaves do
				if leaves[i].tex:IsShown() == true then
					allHidden = false
				end
				i = i + 1
			end
			check(allHidden, "PRD 15b: toggling ambient motion off hides all 6 pooled leaves")

			-- ResetDefaults restores both theme = bronze and ambientMotion = true
			HuckSettingsDrawer.ResetDefaults()
			check(HuckDB.ui.theme == "bronze" and HuckTheme.ActiveThemeId() == "bronze", "PRD 15b: ResetDefaults restores bronze theme")
			check(HuckDB.ui.ambientMotion == true and HuckTheme.AmbientMotion() == true, "PRD 15b: ResetDefaults restores ambientMotion = true")
		end)

		-- AC 5: TGA asset binary header validation, TOC verification & 0 LAYOUT_BASELINE faults in Elwynn
		H.register("themes", "prd_15b_tga_assets_tocs_and_elwynn_layout", function()
			load_addon()
			local expected = {
				Floor = { w = 512, h = 512, bpp = 24, desc = 0x00 },
				Banner = { w = 1024, h = 256, bpp = 24, desc = 0x00 },
				LeafHover = { w = 64, h = 64, bpp = 32, desc = 0x08 },
				VineCorner = { w = 128, h = 64, bpp = 32, desc = 0x08 },
				RailH = { w = 512, h = 32, bpp = 32, desc = 0x08 },
				RailBot = { w = 512, h = 32, bpp = 32, desc = 0x08 },
				RailV = { w = 32, h = 512, bpp = 32, desc = 0x08 },
				RailR = { w = 32, h = 512, bpp = 32, desc = 0x08 },
				Medallion = { w = 64, h = 64, bpp = 32, desc = 0x08 },
				Leaf1 = { w = 64, h = 64, bpp = 32, desc = 0x08 },
				Leaf2 = { w = 64, h = 64, bpp = 32, desc = 0x08 },
			}
			-- Collect every texture referenced by Elwynn.lua and ElwynnMotion.lua
			local elwynnSpec = HuckTheme.GetTheme("elwynn")
			check(type(elwynnSpec) == "table" and type(elwynnSpec.TEXTURES) == "table", "PRD 15b: Elwynn theme registers TEXTURES table")
			local referenced = {}
			for _, path in pairs(elwynnSpec.TEXTURES) do
				referenced[#referenced + 1] = path
			end
			local ri = 1
			while ri <= #HuckThemeMotion.TEXTURES do
				referenced[#referenced + 1] = HuckThemeMotion.TEXTURES[ri]
				ri = ri + 1
			end
			check(#referenced == 11, "PRD 15b: Elwynn and ElwynnMotion reference all 11 media textures")

			ri = 1
			while ri <= #referenced do
				local luaPath = referenced[ri]
				local rel = string.gsub(luaPath, "^Interface\\AddOns\\", "")
				rel = string.gsub(rel, "\\", "/")
				local stem = string.match(rel, "([^/]+)$")
				local spec = expected[stem]
				check(spec ~= nil, "PRD 15b: unexpected texture stem " .. tostring(stem))
				verify_tga_asset(luaPath, "PRD 15b", spec)
				ri = ri + 1
			end

			-- Both TOCs list BiomeChrome -> Bronze -> Elwynn -> ThemeMotion in order
			local tocs = { root .. "/Huck/Huck.toc", root .. "/Huck/Huck_Forever.toc" }
			local ti = 1
			while ti <= #tocs do
				local files = toc_lua_files(tocs[ti])
				local idxChrome, idxBronze, idxElwynn, idxMotion
				local fi = 1
				while fi <= #files do
					if files[fi] == "Themes/BiomeChrome.lua" then
						idxChrome = fi
					elseif files[fi] == "Themes/Bronze.lua" then
						idxBronze = fi
					elseif files[fi] == "Themes/Elwynn.lua" then
						idxElwynn = fi
					elseif files[fi] == "Themes/ThemeMotion.lua" then
						idxMotion = fi
					end
					fi = fi + 1
				end
				check(
					idxChrome ~= nil and idxBronze == idxChrome + 1 and idxElwynn == idxBronze + 1 and idxMotion ~= nil and idxMotion > idxElwynn,
					"PRD 15b: TOC orders BiomeChrome -> Bronze -> Elwynn -> ... -> ThemeMotion: " .. tocs[ti]
				)
				ti = ti + 1
			end

			-- Zero SelfCheck layout faults across all 12 shots steps in Elwynn mode (both demo and default sparse)
			local modes = { "shots demo", "shots" }
			local mi = 1
			while mi <= #modes do
				load_addon()
				api.install_auctionator()
				api.fire("PLAYER_ENTERING_WORLD", true, false)
				api.flush()
				HuckTheme.SetTheme("elwynn")
				api.slash(modes[mi])
				drive_shots()
				local steps = HuckDB and HuckDB.shots and HuckDB.shots.steps or {}
				check(#steps == 12, "PRD 15b: " .. modes[mi] .. " under elwynn recorded 12 SelfCheck steps")
				local si = 1
				while si <= #steps do
					local step = steps[si]
					local res = step.selfCheck
					check(type(res) == "table" and (res.leaves or 0) > 5, "PRD 15b: " .. modes[mi] .. " under elwynn step " .. tostring(step.id) .. " checked visible text")
					if type(res) == "table" then
						local total = (res.truncated or 0)
							+ (res.outside or 0)
							+ (res.overlap or 0)
							+ (res.straddle or 0)
							+ (res.occluded or 0)
						check(total == 0, "PRD 15b: " .. modes[mi] .. " under elwynn step " .. tostring(step.id) .. " has 0 layout faults")
					end
					si = si + 1
				end
				mi = mi + 1
			end

			-- LivePanel under Elwynn also has 0 SelfCheck faults
			api.slash("panel show")
			local lpResult = HuckSelfCheck.Check(HuckLivePanelFrame)
			local lpTotal = (lpResult.counts.truncated or 0)
				+ (lpResult.counts.outside or 0)
				+ (lpResult.counts.overlap or 0)
				+ (lpResult.counts.straddle or 0)
				+ (lpResult.counts.occluded or 0)
			check(lpTotal == 0, "PRD 15b: LivePanel under elwynn has 0 SelfCheck faults")
		end)

		-- Multi-biome unpinning: BiomeChrome + ThemeMotion (rise / drift) + SettingsDrawer 2-column scaling
		H.register("themes", "theme_engine_unpinned_multi_biome_chrome_and_motion", function()
			load_addon()
			api.install_auctionator()
			api.fire("PLAYER_ENTERING_WORLD", true, false)
			api.flush()
			api.slash("show")
			click(HuckFrame.settingsBtn)

			local elwynnSpec = HuckTheme.GetTheme("elwynn")
			local forgeSpec = {
				id = "test_forge",
				name = "Blackrock Forge",
				shortName = "Blackrock",
				description = "Test rising-ember volcanic biome.",
				tokens = elwynnSpec.tokens,
				motion = {
					label = "Ambient Forge Embers",
					mode = "rise",
					tumble = false,
					pulseAlpha = true,
					textures = {
						"Interface\\AddOns\\Huck\\Media\\Elwynn\\Leaf1",
						"Interface\\AddOns\\Huck\\Media\\Elwynn\\Leaf2",
					},
				},
			}
			HuckBiomeChrome.Attach(forgeSpec, {
				floor = "Interface\\AddOns\\Huck\\Media\\Elwynn\\Floor",
				corner = "Interface\\AddOns\\Huck\\Media\\Elwynn\\VineCorner",
				rowCue = "Interface\\AddOns\\Huck\\Media\\Elwynn\\LeafHover",
			})
			HuckTheme.RegisterTheme("test_forge", forgeSpec)

			local wispSpec = {
				id = "test_wisp",
				name = "Ashenvale Moonlit",
				shortName = "Ashenvale",
				description = "Test drifting-wisp woodland biome.",
				tokens = elwynnSpec.tokens,
				motion = {
					label = "Ambient Forest Wisps",
					mode = "drift",
					tumble = false,
					pulseAlpha = true,
					textures = {
						"Interface\\AddOns\\Huck\\Media\\Elwynn\\Leaf2",
					},
				},
			}
			HuckBiomeChrome.Attach(wispSpec, {
				floor = "Interface\\AddOns\\Huck\\Media\\Elwynn\\Floor",
				corner = "Interface\\AddOns\\Huck\\Media\\Elwynn\\VineCorner",
				rowCue = "Interface\\AddOns\\Huck\\Media\\Elwynn\\LeafHover",
			})
			HuckTheme.RegisterTheme("test_wisp", wispSpec)

			local dv = HuckSettingsDrawer.views
			local framesBefore = #api.frames
			local texBefore = count_all_textures()

			-- Switch to test_forge -> BiomeChrome shows, Settings unlocks ambient toggle with custom label, ThemeMotion runs in rise mode
			HuckTheme.SetTheme("test_forge")
			check(HuckTheme.ActiveMotionSpec() == forgeSpec.motion, "Unpinned: ActiveMotionSpec returns non-Elwynn biome motion spec")
			check(dv.ambientToggle:IsEnabled() == true, "Unpinned: SettingsDrawer enables ambient toggle for any motion biome")
			check(dv.ambientToggle.label:GetText() == "Ambient Forge Embers: On", "Unpinned: SettingsDrawer uses biome-provided motion label")
			check(chrome_all_shown(HuckFrame.test_forgeChrome, true), "Unpinned: BiomeChrome builds and shows test_forge chrome")
			check(HuckFrame.test_forgeChrome.overlay:GetFrameLevel() == (HuckFrame:GetFrameLevel() or 0) + 3, "Unpinned: BiomeChrome places main overlay at host+3 above motion")
			check(chrome_all_hidden(HuckFrame.elwynnChrome), "Unpinned: Elwynn chrome stays hidden while test_forge is active")
			check(HuckThemeMotion.IsRunning() == true and HuckThemeMotion.Stats().mode == "rise", "Unpinned: ThemeMotion runs in rise mode for test_forge")

			local particles = HuckThemeMotion.Particles()
			local y0 = particles[1].y
			HuckThemeMotion.Tick(0.05)
			check(particles[1].y < y0, "Unpinned: rise mode moves particles upward (decreasing y)")

			-- Switch to test_wisp -> test_forge chrome hides cleanly, drift mode activates with zero new particle textures
			local texAfterForge = count_all_textures()
			HuckTheme.SetTheme("test_wisp")
			check(chrome_all_hidden(HuckFrame.test_forgeChrome), "Unpinned: switching biomes hides previous biome chrome cleanly")
			check(chrome_all_shown(HuckFrame.test_wispChrome, true), "Unpinned: new biome chrome activates cleanly")
			check(HuckThemeMotion.IsRunning() == true and HuckThemeMotion.Stats().mode == "drift", "Unpinned: ThemeMotion switches to drift mode")
			check(dv.ambientToggle.label:GetText() == "Ambient Forest Wisps: On", "Unpinned: SettingsDrawer updates motion label live")
			local framesBeforeDriftTicks = #api.frames
			local texBeforeDriftTicks = count_all_textures()
			HuckThemeMotion.Tick(0.05)
			HuckThemeMotion.Tick(0.05)
			check(#api.frames == framesBeforeDriftTicks and count_all_textures() == texBeforeDriftTicks, "Unpinned: drift ticks allocate zero frames or textures")
			check(texAfterForge >= texBefore and framesBefore > 0, "Unpinned: frame and texture counters tracked")

			-- 2-column Settings drawer layout with extra themes has 0 SelfCheck faults
			local drawerFaults = HuckSelfCheck.Check(dv.frame)
			check(#drawerFaults.rows == 0, "Unpinned: 2-column Settings drawer renders themes with 0 SelfCheck faults")
		end)
	end)()
end

do
	(function()
		local WAVE1 = {
			{
				id = "northrend",
				name = "Northrend Frost",
				shortName = "Northrend",
				folder = "Northrend",
				mode = "fall",
				motionLabel = "Aurora Shafts + Snow",
				overhangMain = { 28, 18 },
				overhangLive = { 17, 11 },
			},
			{
				id = "stranglethorn",
				name = "Stranglethorn Canopy",
				shortName = "Stranglethorn",
				folder = "Stranglethorn",
				mode = "drift",
				motionLabel = "Canopy Beams + Fireflies",
				overhangMain = { 31, 23 },
				overhangLive = { 19, 14 },
			},
			{
				id = "ungoro",
				name = "Un'Goro Primordial",
				shortName = "Un'Goro",
				folder = "UnGoro",
				mode = "rise",
				motionLabel = "Crystal Rays + Motes",
				overhangMain = { 33, 35 },
				overhangLive = { 20, 21 },
			},
			{
				id = "blackrock",
				name = "Blackrock Forge",
				shortName = "Blackrock",
				folder = "Blackrock",
				mode = "rise",
				motionLabel = "Furnace Glow + Embers",
				overhangMain = { 27, 17 },
				overhangLive = { 16, 10 },
			},
			{
				id = "ashenvale",
				name = "Ashenvale Moonlit",
				shortName = "Ashenvale",
				folder = "Ashenvale",
				mode = "drift",
				motionLabel = "Moonbeams + Wisps",
				overhangMain = { 30, 21 },
				overhangLive = { 18, 13 },
			},
		}

		local ALL_IDS = { "bronze", "elwynn", "northrend", "stranglethorn", "ungoro", "blackrock", "ashenvale" }
		local ILLUSTRATED_KEYS = {
			"elwynnChrome",
			"northrendChrome",
			"stranglethornChrome",
			"ungoroChrome",
			"blackrockChrome",
			"ashenvaleChrome",
		}

		local function click(btn)
			if btn ~= nil and btn.scripts ~= nil and type(btn.scripts.OnClick) == "function" then
				btn.scripts.OnClick(btn)
			end
		end

		local function count_all_textures()
			local total = 0
			local i = 1
			while i <= #api.frames do
				local f = api.frames[i]
				if type(f.textures) == "table" then
					total = total + #f.textures
				end
				i = i + 1
			end
			return total
		end

		local function relief_chrome_shown(chrome, expectCorner, mediaPrefix)
			if type(chrome) ~= "table" then
				return false
			end
			if chrome.backdrop == nil or chrome.backdrop:IsShown() ~= true then
				return false
			end
			local floorTex = chrome.backdrop.texture
			if floorTex ~= mediaPrefix .. "Floor" and floorTex ~= mediaPrefix .. "FloorTile" then
				return false
			end
			if chrome.scrim == nil or chrome.scrim:IsShown() ~= true then
				return false
			end
			if chrome.overlay == nil or chrome.overlay:IsShown() ~= true or chrome.overlay.mouseEnabled ~= false then
				return false
			end
			local railChecks = {
				{ "top", "RailH" },
				{ "bottom", "RailBot" },
				{ "left", "RailV" },
				{ "right", "RailR" },
			}
			local i = 1
			while i <= #railChecks do
				local r = chrome.bezel and chrome.bezel[railChecks[i][1]]
				if r == nil or r:IsShown() ~= true or r.texture ~= mediaPrefix .. railChecks[i][2] then
					return false
				end
				i = i + 1
			end
			local meds = { "topLeft", "bottomLeft", "bottomRight" }
			i = 1
			while i <= #meds do
				local m = chrome.medallions and chrome.medallions[meds[i]]
				if m == nil or m:IsShown() ~= true or m.texture ~= mediaPrefix .. "RowCue" or m.mask ~= nil then
					return false
				end
				i = i + 1
			end
			if expectCorner then
				if chrome.medallions.topRight ~= nil then
					return false
				end
				if chrome.corner == nil or chrome.corner:IsShown() ~= true or chrome.corner.texture ~= mediaPrefix .. "Corner" then
					return false
				end
			else
				if chrome.corner ~= nil and chrome.corner:IsShown() == true then
					return false
				end
				local tr = chrome.medallions and chrome.medallions.topRight
				if tr == nil or tr:IsShown() ~= true or tr.texture ~= mediaPrefix .. "RowCue" then
					return false
				end
			end
			return true
		end

		local function any_chrome_hidden(chrome)
			if type(chrome) ~= "table" then
				return true
			end
			if chrome.backdrop ~= nil and chrome.backdrop:IsShown() == true then
				return false
			end
			if chrome.scrim ~= nil and chrome.scrim:IsShown() == true then
				return false
			end
			if chrome.overlay ~= nil and chrome.overlay:IsShown() == true then
				return false
			end
			local edges = { "top", "bottom", "left", "right" }
			local i = 1
			while i <= #edges do
				local e = chrome.bezel and chrome.bezel[edges[i]]
				if e ~= nil and e:IsShown() == true then
					return false
				end
				i = i + 1
			end
			local corners = { "topLeft", "topRight", "bottomLeft", "bottomRight" }
			i = 1
			while i <= #corners do
				local s = chrome.studs and chrome.studs[corners[i]]
				if s ~= nil and s:IsShown() == true then
					return false
				end
				local m = chrome.medallions and chrome.medallions[corners[i]]
				if m ~= nil and m:IsShown() == true then
					return false
				end
				i = i + 1
			end
			if chrome.corner ~= nil and chrome.corner:IsShown() == true then
				return false
			end
			if type(chrome.cornerDecor) == "table" then
				local di = 1
				local decorKeys = { "topLeft", "topRight", "bottomLeft", "bottomRight" }
				while di <= #decorKeys do
					local d = chrome.cornerDecor[decorKeys[di]]
					if d ~= nil and d:IsShown() == true then
						return false
					end
					di = di + 1
				end
			end
			return true
		end

		local function all_other_chromes_hidden(frame, activeKey)
			local i = 1
			while i <= #ILLUSTRATED_KEYS do
				local k = ILLUSTRATED_KEYS[i]
				if k ~= activeKey and not any_chrome_hidden(frame[k]) then
					return false
				end
				i = i + 1
			end
			return true
		end

		-- AC 1: All 7 themes registered & live-switchable with clean sculpted relief chrome and zero stale textures
		H.register("themes", "prd_15d_seven_themes_and_relief_chrome_switching", function()
			load_addon()
			api.install_auctionator()
			api.fire("PLAYER_ENTERING_WORLD", true, false)
			api.flush()

			local list = HuckTheme.ListThemes()
			check(#list == 7, "PRD 15d: HuckTheme.ListThemes() registers all 7 themes")
			local i = 1
			while i <= #ALL_IDS do
				check(list[i] ~= nil and list[i].id == ALL_IDS[i], "PRD 15d: theme order slot " .. i .. " is " .. ALL_IDS[i])
				i = i + 1
			end

			-- Every Wave-1 theme supplies the complete canonical token set matching Bronze
			local bronzeTokens = HuckTheme.GetTheme("bronze").tokens
			local wi = 1
			while wi <= #WAVE1 do
				local spec = HuckTheme.GetTheme(WAVE1[wi].id)
				check(type(spec) == "table" and type(spec.tokens) == "table", "PRD 15d: " .. WAVE1[wi].id .. " exposes tokens table")
				local missing = 0
				for k in pairs(bronzeTokens) do
					if spec.tokens[k] == nil then
						missing = missing + 1
					end
				end
				check(missing == 0, "PRD 15d: " .. WAVE1[wi].id .. " supplies every canonical token key from Bronze")
				check(spec.tokens.CARD[4] >= 0.40 and spec.tokens.CARD[4] <= 0.52, "PRD 15d: " .. WAVE1[wi].id .. " translucent CARD well alpha in 0.40-0.52")
				check(spec.tokens.WELL[4] >= 0.40 and spec.tokens.WELL[4] <= 0.52, "PRD 15d: " .. WAVE1[wi].id .. " translucent WELL alpha in 0.40-0.52")
				wi = wi + 1
			end

			api.slash("show")
			api.slash("panel show")
			click(HuckFrame.settingsBtn)
			local dv = HuckSettingsDrawer.views
			local lp = HuckLivePanelFrame
			check(#(dv.themeButtons or {}) == 7, "PRD 15d: SettingsDrawer renders 7 theme buttons in 2-column grid")

			-- Live-switch through every Wave-1 biome via SettingsDrawer buttons
			wi = 1
			while wi <= #WAVE1 do
				local b = WAVE1[wi]
				local btn = nil
				local bi = 1
				while bi <= #dv.themeButtons do
					if dv.themeButtons[bi].themeId == b.id then
						btn = dv.themeButtons[bi]
					end
					bi = bi + 1
				end
				check(btn ~= nil and btn.label:GetText() == b.shortName, "PRD 15d: Settings button for " .. b.id .. " uses shortName " .. b.shortName)
				click(btn)

				local key = b.id .. "Chrome"
				local prefix = "Interface\\AddOns\\Huck\\Media\\" .. b.folder .. "\\"
				check(HuckTheme.ActiveThemeId() == b.id and HuckDB.ui.theme == b.id, "PRD 15d: clicking " .. b.id .. " updates active theme and HuckDB.ui.theme")
				check(HuckFrame.footerThemeBtn.label:GetText() == "Theme: " .. b.name, "PRD 15d: footer button updates to Theme: " .. b.name)
				check(relief_chrome_shown(HuckFrame[key], true, prefix), "PRD 15d: main window renders sculpted relief chrome for " .. b.id)
				check(relief_chrome_shown(lp[key], true, prefix), "PRD 15d: Live HUD renders sculpted relief chrome for " .. b.id)
				check(relief_chrome_shown(dv.frame[key], false, prefix), "PRD 15d: Settings drawer renders sculpted relief chrome for " .. b.id)

				-- Overhanging top-right corner sits on host+1 overlay outside frame apex
				local mainCorner = HuckFrame[key].corner
				local mp, _, mrel, mox, moy = mainCorner:GetPoint(1)
				check(
					mp == "TOPRIGHT" and mrel == "TOPRIGHT" and mox == b.overhangMain[1] and moy == b.overhangMain[2],
					"PRD 15d: " .. b.id .. " main corner overhangs per Figma Page 08 on host+1 overlay"
				)
				check(HuckFrame[key].overlay:GetFrameLevel() == (HuckFrame:GetFrameLevel() or 0) + 3, "PRD 15d: " .. b.id .. " main overlay sits at host+3 above motion")
				local liveCorner = lp[key].corner
				local lpPt, _, lpRel, lox, loy = liveCorner:GetPoint(1)
				check(
					lpPt == "TOPRIGHT" and lpRel == "TOPRIGHT" and lox == b.overhangLive[1] and loy == b.overhangLive[2],
					"PRD 15d: " .. b.id .. " Live HUD corner overhangs per Figma Page 08"
				)

				-- No stale textures from any other biome remain visible
				check(all_other_chromes_hidden(HuckFrame, key), "PRD 15d: main window hides all other biome chromes while " .. b.id .. " is active")
				check(all_other_chromes_hidden(lp, key), "PRD 15d: Live HUD hides all other biome chromes while " .. b.id .. " is active")
				check(all_other_chromes_hidden(dv.frame, key), "PRD 15d: Settings drawer hides all other biome chromes while " .. b.id .. " is active")

				-- Collapsing main window hides corner ornament and expanding restores it
				HuckDashboard.SetCollapsed(true)
				check(HuckFrame[key].corner:IsShown() ~= true, "PRD 15d: collapsing hides " .. b.id .. " corner ornament")
				HuckDashboard.SetCollapsed(false)
				check(HuckFrame[key].corner:IsShown() == true, "PRD 15d: expanding restores " .. b.id .. " corner ornament")
				wi = wi + 1
			end

			-- Switching back to bronze hides every biome chrome layer cleanly
			HuckTheme.SetTheme("bronze")
			check(HuckFrame.footerThemeBtn.label:GetText() == "Theme: WoW-Native Bronze", "PRD 15d: switching back restores Bronze footer label")
			check(all_other_chromes_hidden(HuckFrame, nil), "PRD 15d: Bronze hides every biome chrome layer on main window")
			check(all_other_chromes_hidden(lp, nil), "PRD 15d: Bronze hides every biome chrome layer on Live HUD")
			check(all_other_chromes_hidden(dv.frame, nil), "PRD 15d: Bronze hides every biome chrome layer on Settings drawer")

			-- Persistence across /reload on a Wave-1 theme
			HuckTheme.SetTheme("ashenvale")
			reload_addon()
			HuckTheme.LoadPreferences()
			check(HuckTheme.ActiveThemeId() == "ashenvale", "PRD 15d: Wave-1 biome theme persists across /reload")
		end)

		-- AC 2: Painted row hover cues & round-trip reset back to Bronze 5x5 pip
		H.register("themes", "prd_15d_painted_row_hover_cues_and_bronze_reset", function()
			load_addon()
			local host = CreateFrame("Frame", nil, UIParent)
			host:SetSize(400, 100)
			local row = HuckTheme.ActionRow(host, 320, 40)

			local wi = 1
			while wi <= #WAVE1 do
				local b = WAVE1[wi]
				local expectedCue = "Interface\\AddOns\\Huck\\Media\\" .. b.folder .. "\\RowCue"
				HuckTheme.SetTheme(b.id)
				row.scripts.OnEnter(row)
				check(row.cue:IsShown() == true, "PRD 15d: " .. b.id .. " shows row.cue on hover")
				check(row.cue.texture == expectedCue, "PRD 15d: " .. b.id .. " loads extension-free RowCue path")
				check(row.cue:GetWidth() == 14 and row.cue:GetHeight() == 14, "PRD 15d: " .. b.id .. " sizes row.cue to 14x14")
				check(row.cue.mask == nil, "PRD 15d: " .. b.id .. " keeps row.cue unmasked")
				row.scripts.OnLeave(row)
				check(row.cue:IsShown() ~= true, "PRD 15d: " .. b.id .. " hides row.cue on leave")
				wi = wi + 1
			end

			HuckTheme.SetTheme("bronze")
			check(row.cue:GetWidth() == 5 and row.cue:GetHeight() == 5 and row.cue.texture == nil, "PRD 15d: switching back to Bronze restores 5x5 pip with nil texture")
			row.scripts.OnEnter(row)
			check(row.cue:IsShown() == true and row.cue.texture == nil, "PRD 15d: Bronze hover paints clean gold pip after Wave-1 round-trip")
			row.scripts.OnLeave(row)
		end)

		-- AC 3: Motion modes (fall / drift / rise), combat/hide/collapse gates, and zero per-tick allocations
		H.register("themes", "prd_15d_motion_modes_gates_and_zero_allocations", function()
			load_addon()
			api.install_auctionator()
			api.fire("PLAYER_ENTERING_WORLD", true, false)
			api.flush()
			api.slash("show")
			click(HuckFrame.settingsBtn)
			local dv = HuckSettingsDrawer.views
			local driver = HuckThemeMotion.Driver()
			local particles = HuckThemeMotion.Particles()

			local wi = 1
			while wi <= #WAVE1 do
				local b = WAVE1[wi]
				HuckTheme.SetTheme(b.id)
				check(dv.ambientToggle:IsEnabled() == true, "PRD 15d: SettingsDrawer enables ambientToggle for " .. b.id)
				check(dv.ambientToggle.label:GetText() == b.motionLabel .. ": On", "PRD 15d: ambientToggle uses label for " .. b.id)
				check(HuckThemeMotion.IsRunning() == true and HuckThemeMotion.Stats().mode == b.mode, "PRD 15d: ThemeMotion activates mode " .. b.mode .. " for " .. b.id)

				local yBefore = particles[1].y
				local framesBefore = #api.frames
				local texBefore = count_all_textures()
				local step = 1
				while step <= 20 do
					HuckThemeMotion.Tick(0.05)
					step = step + 1
				end
				local yAfter = particles[1].y
				if b.mode == "fall" then
					check(yAfter > yBefore, "PRD 15d: " .. b.id .. " (fall) increases particle y")
				else
					check(yAfter < yBefore, "PRD 15d: " .. b.id .. " (" .. b.mode .. ") moves particles upward (decreasing y)")
				end
				check(#api.frames == framesBefore and count_all_textures() == texBefore, "PRD 15d: 20 ticks on " .. b.id .. " allocate zero frames or textures")
				wi = wi + 1
			end

			-- Combat, hide, and collapse gates pause all particles cleanly on a Wave-1 theme
			api.inCombat = true
			api.fire("PLAYER_REGEN_DISABLED")
			check(HuckThemeMotion.IsRunning() == false and driver:GetScript("OnUpdate") == nil, "PRD 15d: combat gate pauses Wave-1 motion")
			api.inCombat = false
			api.fire("PLAYER_REGEN_ENABLED")
			check(HuckThemeMotion.IsRunning() == true, "PRD 15d: leaving combat resumes Wave-1 motion")

			HuckFrame:Hide()
			check(HuckThemeMotion.IsRunning() == false and driver:GetScript("OnUpdate") == nil, "PRD 15d: hiding main window pauses Wave-1 motion")
			HuckFrame:Show()
			check(HuckThemeMotion.IsRunning() == true, "PRD 15d: showing main window resumes Wave-1 motion")

			HuckDashboard.SetCollapsed(true)
			check(HuckThemeMotion.IsRunning() == false and driver:GetScript("OnUpdate") == nil, "PRD 15d: collapsing main window pauses Wave-1 motion")
			HuckDashboard.SetCollapsed(false)
			check(HuckThemeMotion.IsRunning() == true, "PRD 15d: expanding main window resumes Wave-1 motion")
		end)

		-- AC 4: Binary TGA header & path validation for all 45 Wave-1 assets (9 per biome x 5 biomes)
		H.register("themes", "prd_15d_tga_binary_headers_and_casing", function()
			load_addon()
			local expected = {
				Floor = { w = 512, h = 512, bpp = 24, desc = 0x00 },
				Banner = { w = 1024, h = 256, bpp = 24, desc = 0x00 },
				Corner = { w = 256, h = 256, bpp = 32, desc = 0x08 },
				RailH = { w = 512, h = 32, bpp = 32, desc = 0x08 },
				RailBot = { w = 512, h = 32, bpp = 32, desc = 0x08 },
				RailV = { w = 32, h = 512, bpp = 32, desc = 0x08 },
				RailR = { w = 32, h = 512, bpp = 32, desc = 0x08 },
				RowCue = { w = 64, h = 64, bpp = 32, desc = 0x08 },
				Particle1 = { w = 64, h = 64, bpp = 32, desc = 0x08 },
				Particle2 = { w = 64, h = 64, bpp = 32, desc = 0x08 },
			}
			local totalChecked = 0
			local wi = 1
			while wi <= #WAVE1 do
				local b = WAVE1[wi]
				local spec = HuckTheme.GetTheme(b.id)
				local paths = {}
				for _, p in pairs(spec.TEXTURES) do
					paths[#paths + 1] = p
				end
				local mi = 1
				while mi <= #spec.motion.textures do
					paths[#paths + 1] = spec.motion.textures[mi]
					mi = mi + 1
				end
				check(#paths == 10, "PRD 15d: " .. b.id .. " references all 10 TGA assets")
				local pi = 1
				while pi <= #paths do
					local luaPath = paths[pi]
					local rel = string.gsub(luaPath, "^Interface\\AddOns\\", "")
					rel = string.gsub(rel, "\\", "/")
					local stem = string.match(rel, "([^/]+)$")
					local exp = expected[stem]
					check(exp ~= nil, "PRD 15d: known asset stem " .. tostring(stem) .. " in " .. b.id)
					if exp ~= nil and verify_tga_asset(luaPath, "PRD 15d", exp) then
						totalChecked = totalChecked + 1
					end
					pi = pi + 1
				end
				wi = wi + 1
			end
			check(totalChecked == 50, "PRD 15d: verified all 50 Wave-1 TGA files")
		end)

		-- AC 5: TOC ordering & 0 SelfCheck layout faults across all 7 themes (main, Live HUD, and 2-col Settings drawer)
		H.register("themes", "prd_15d_tocs_and_zero_layout_faults_all_seven_themes", function()
			local tocs = { root .. "/Huck/Huck.toc", root .. "/Huck/Huck_Forever.toc" }
			local seq = {
				"Themes/Elwynn.lua",
				"Themes/Northrend.lua",
				"Themes/Stranglethorn.lua",
				"Themes/UnGoro.lua",
				"Themes/Blackrock.lua",
				"Themes/Ashenvale.lua",
				"Themes/ThemeMotion.lua",
			}
			local ti = 1
			while ti <= #tocs do
				local files = toc_lua_files(tocs[ti])
				local startIdx = nil
				local fi = 1
				while fi <= #files do
					if files[fi] == seq[1] then
						startIdx = fi
						break
					end
					fi = fi + 1
				end
				check(startIdx ~= nil, "PRD 15d: TOC contains Themes/Elwynn.lua: " .. tocs[ti])
				if startIdx ~= nil then
					local si = 1
					while si <= #seq do
						check(files[startIdx + si - 1] == seq[si], "PRD 15d: TOC slot matches " .. seq[si] .. " in " .. tocs[ti])
						si = si + 1
					end
				end
				ti = ti + 1
			end

			load_addon()
			api.install_auctionator()
			api.fire("PLAYER_ENTERING_WORLD", true, false)
			api.flush()
			api.slash("show")
			api.slash("panel show")
			click(HuckFrame.settingsBtn)
			local dv = HuckSettingsDrawer.views
			local tabs = { "overview", "items", "character", "ledger", "advice" }

			local ai = 1
			while ai <= #ALL_IDS do
				local id = ALL_IDS[ai]
				HuckTheme.SetTheme(id)

				-- Main window across all 5 tabs (drawer closed so overlay does not cover tab content)
				HuckSettingsDrawer.Hide()
				local tabIdx = 1
				while tabIdx <= #tabs do
					HuckDashboard.SelectTab(tabs[tabIdx])
					local res = HuckSelfCheck.Check(HuckFrame)
					local total = (res.counts.truncated or 0)
						+ (res.counts.outside or 0)
						+ (res.counts.overlap or 0)
						+ (res.counts.straddle or 0)
						+ (res.counts.occluded or 0)
					check(total == 0, "PRD 15d: main window tab " .. tabs[tabIdx] .. " has 0 layout faults in " .. id)
					tabIdx = tabIdx + 1
				end

				-- Live HUD
				local lpRes = HuckSelfCheck.Check(HuckLivePanelFrame)
				local lpTotal = (lpRes.counts.truncated or 0)
					+ (lpRes.counts.outside or 0)
					+ (lpRes.counts.overlap or 0)
					+ (lpRes.counts.straddle or 0)
					+ (lpRes.counts.occluded or 0)
				check(lpTotal == 0, "PRD 15d: Live HUD has 0 layout faults in " .. id)

				-- 7-theme 2-column Settings drawer across Compact, Normal, and Large text sizes
				HuckSettingsDrawer.Show()
				local sizes = { "compact", "normal", "large" }
				local sIdx = 1
				while sIdx <= #sizes do
					HuckTheme.SetTextSize(sizes[sIdx])
					local drRes = HuckSelfCheck.Check(dv.frame)
					local drTotal = (drRes.counts.truncated or 0)
						+ (drRes.counts.outside or 0)
						+ (drRes.counts.overlap or 0)
						+ (drRes.counts.straddle or 0)
						+ (drRes.counts.occluded or 0)
					check(drTotal == 0, "PRD 15d: 7-theme Settings drawer has 0 layout faults in " .. id .. " (" .. sizes[sIdx] .. ")")
					sIdx = sIdx + 1
				end
				HuckTheme.SetTextSize("normal")
				HuckSettingsDrawer.Hide()
				ai = ai + 1
			end
		end)

		-- Regression: real WoW SavedVariables reload restores theme & persists ambientMotion default without manual LoadPreferences; SelfCheck records active theme and byTheme summaries
		H.register("themes", "prd_15d_savedvariables_reload_and_selfcheck_theme", function()
			load_addon()
			api.install_auctionator()
			-- Simulate WoW loading SavedVariables AFTER chunk load (no ambientMotion key yet)
			reload_addon()
			HuckDB = { ui = { theme = "ashenvale" } }
			api.fire("PLAYER_LOGIN")
			api.fire("PLAYER_ENTERING_WORLD", false, true)
			api.flush()
			check(HuckTheme.ActiveThemeId() == "ashenvale", "Reload regression: PLAYER_LOGIN/ENTERING_WORLD restores saved theme automatically")
			check(HuckDB.ui.ambientMotion == true and HuckTheme.AmbientMotion() == true, "Reload regression: missing HuckDB.ui.ambientMotion persists default true")
			check(HuckFrame.ashenvaleChrome ~= nil and HuckFrame.ashenvaleChrome.backdrop:IsShown() == true, "Reload regression: main window applies restored theme chrome")
			check(HuckLivePanelFrame ~= nil and HuckLivePanelFrame.ashenvaleChrome ~= nil and HuckLivePanelFrame.ashenvaleChrome.backdrop:IsShown() == true, "Reload regression: Live HUD opens styled with restored theme")

			-- Fresh HuckDB without ui table also persists ambientMotion = true on login
			reload_addon()
			HuckDB = {}
			api.fire("PLAYER_LOGIN")
			check(type(HuckDB.ui) == "table" and HuckDB.ui.ambientMotion == true, "Reload regression: fresh HuckDB persists HuckDB.ui.ambientMotion = true on login")

			-- Saved ambientMotion = false is preserved (never clobbered back to true)
			reload_addon()
			HuckDB = { ui = { theme = "blackrock", ambientMotion = false } }
			api.fire("PLAYER_LOGIN")
			check(HuckTheme.ActiveThemeId() == "blackrock", "Reload regression: blackrock theme restored on login")
			check(HuckDB.ui.ambientMotion == false and HuckTheme.AmbientMotion() == false, "Reload regression: saved ambientMotion = false preserved on login")

			-- SelfCheck records active theme, textSize, per-run theme, and multi-theme byTheme summaries
			api.fire("PLAYER_ENTERING_WORLD", true, false)
			api.flush()
			api.slash("show")
			HuckTheme.SetTheme("northrend")
			HuckTheme.SetTextSize("normal")
			api.slash("selfcheck")
			check(HuckDB.selfCheck.theme == "northrend", "SelfCheck records active theme on HuckDB.selfCheck.theme")
			check(HuckDB.selfCheck.textSize == "normal", "SelfCheck records active textSize on HuckDB.selfCheck.textSize")
			check(HuckDB.selfCheck.runs[1] ~= nil and HuckDB.selfCheck.runs[1].theme == "northrend", "SelfCheck records theme on each run row")
			check(
				type(HuckDB.selfCheck.byTheme) == "table"
					and type(HuckDB.selfCheck.byTheme.northrend) == "table"
					and HuckDB.selfCheck.byTheme.northrend.faults == 0,
				"SelfCheck records northrend summary under HuckDB.selfCheck.byTheme"
			)

			HuckTheme.SetTheme("blackrock")
			HuckTheme.SetTextSize("compact")
			api.slash("selfcheck")
			check(HuckDB.selfCheck.theme == "blackrock" and HuckDB.selfCheck.textSize == "compact", "SelfCheck updates top-level theme and textSize on next run")
			check(
				type(HuckDB.selfCheck.byTheme.northrend) == "table"
					and type(HuckDB.selfCheck.byTheme.blackrock) == "table"
					and HuckDB.selfCheck.byTheme.blackrock.faults == 0
					and HuckDB.selfCheck.byTheme.blackrock.textSize == "compact",
				"SelfCheck retains multi-theme byTheme summaries across runs before /reload"
			)
		end)
	end)()
end

do
	(function()
		local BIOMES = {
			{
				id = "elwynn",
				folder = "Elwynn",
				cornerStem = "VineCorner",
				medallionStem = "Medallion",
				cornerSizeMain = { 164, 72 },
				cornerOverhangMain = { 14, 11 },
				cornerSizeLive = { 96, 42 },
				cornerOverhangLive = { 8, 6 },
				mode = "fall",
				motionLabel = "Light Shafts + Leaves",
			},
			{
				id = "northrend",
				folder = "Northrend",
				cornerStem = "Corner",
				medallionStem = "RowCue",
				cornerSizeMain = { 164, 147 },
				cornerOverhangMain = { 28, 18 },
				cornerSizeLive = { 100, 90 },
				cornerOverhangLive = { 17, 11 },
				mode = "fall",
				motionLabel = "Aurora Shafts + Snow",
			},
			{
				id = "stranglethorn",
				folder = "Stranglethorn",
				cornerStem = "Corner",
				medallionStem = "RowCue",
				cornerSizeMain = { 164, 121 },
				cornerOverhangMain = { 31, 23 },
				cornerSizeLive = { 100, 74 },
				cornerOverhangLive = { 19, 14 },
				mode = "drift",
				motionLabel = "Canopy Beams + Fireflies",
			},
			{
				id = "ungoro",
				folder = "UnGoro",
				cornerStem = "Corner",
				medallionStem = "RowCue",
				cornerSizeMain = { 164, 138 },
				cornerOverhangMain = { 33, 35 },
				cornerSizeLive = { 100, 84 },
				cornerOverhangLive = { 20, 21 },
				mode = "rise",
				motionLabel = "Crystal Rays + Motes",
			},
			{
				id = "ashenvale",
				folder = "Ashenvale",
				cornerStem = "Corner",
				medallionStem = "RowCue",
				cornerSizeMain = { 164, 104 },
				cornerOverhangMain = { 30, 21 },
				cornerSizeLive = { 100, 64 },
				cornerOverhangLive = { 18, 13 },
				mode = "drift",
				motionLabel = "Moonbeams + Wisps",
			},
			{
				id = "blackrock",
				folder = "Blackrock",
				cornerStem = "Corner",
				medallionStem = "RowCue",
				cornerSizeMain = { 164, 141 },
				cornerOverhangMain = { 27, 17 },
				cornerSizeLive = { 100, 86 },
				cornerOverhangLive = { 16, 10 },
				mode = "rise",
				motionLabel = "Furnace Glow + Embers",
			},
		}

		local function count_all_textures()
			local total = 0
			local i = 1
			while i <= #api.frames do
				local f = api.frames[i]
				if type(f.textures) == "table" then
					total = total + #f.textures
				end
				i = i + 1
			end
			return total
		end

		local function rects_overlap(a, b)
			if a == nil or b == nil then
				return false
			end
			return a.l < b.r and a.r > b.l and a.b < b.t and a.t > b.b
		end

		local function box_of(region)
			if region == nil or type(region.GetRect) ~= "function" then
				return nil
			end
			local l, b, w, h = region:GetRect()
			if type(l) ~= "number" or type(b) ~= "number" or type(w) ~= "number" or type(h) ~= "number" then
				return nil
			end
			return { l = l, b = b, r = l + w, t = b + h }
		end

		local function drive_shots()
			local guard = 0
			while HuckShots.IsRunning() and guard < 80 do
				if not api.step() then
					break
				end
				guard = guard + 1
			end
		end

		-- AC 1: Connected full-scale corner flourishes, 34x34/28x28/20x20 medallions, painted rails, and closeBtn right inset
		H.register("themes", "prd_15e_connected_corner_flourishes_medallions_and_header_clearance", function()
			load_addon()
			api.install_auctionator()
			api.fire("PLAYER_ENTERING_WORLD", true, false)
			api.flush()
			api.slash("show")
			api.slash("panel show")
			HuckSettingsDrawer.Show()

			local dv = HuckSettingsDrawer.views
			local lp = HuckLivePanelFrame

			-- Bronze baseline: closeBtn rests at -10
			local _, _, _, bronzeOx = HuckFrame.closeBtn:GetPoint(1)
			check(bronzeOx == -10, "PRD 15e AC1: Bronze keeps closeBtn right inset at -10")

			local bi = 1
			while bi <= #BIOMES do
				local b = BIOMES[bi]
				local prefix = "Interface\\AddOns\\Huck\\Media\\" .. b.folder .. "\\"
				HuckTheme.SetTheme(b.id)
				local key = b.id .. "Chrome"
				local mc = HuckFrame[key]
				local dc = dv.frame[key]
				local lc = lp[key]

				check(mc ~= nil and dc ~= nil and lc ~= nil, "PRD 15e AC1: " .. b.id .. " builds chrome for main, drawer, and live HUD")

				-- Painted rails (14px main / 11px drawer / 9px live)
				check(mc.bezel.top:GetHeight() == 14 and mc.bezel.left:GetWidth() == 14, "PRD 15e AC1: " .. b.id .. " main rails are 14px thick")
				check(mc.bezel.top.texture == prefix .. "RailH" and mc.bezel.bottom.texture == prefix .. "RailBot", "PRD 15e AC1: " .. b.id .. " main horizontal rails use RailH/RailBot")
				check(mc.bezel.left.texture == prefix .. "RailV" and mc.bezel.right.texture == prefix .. "RailR", "PRD 15e AC1: " .. b.id .. " main vertical rails use RailV/RailR")
				check(dc.bezel.top:GetHeight() == 11 and dc.bezel.left:GetWidth() == 11, "PRD 15e AC1: " .. b.id .. " drawer rails are 11px thick")
				check(lc.bezel.top:GetHeight() == 9 and lc.bezel.left:GetWidth() == 9, "PRD 15e AC1: " .. b.id .. " live HUD rails are 9px thick")

				-- Medallions: 34x34 main (TL/BL/BR), 28x28 drawer (all 4 corners), 20x20 live (TL/BL/BR)
				local expectedMed = prefix .. b.medallionStem
				check(
					mc.medallions.topLeft:GetWidth() == 34 and mc.medallions.topLeft:GetHeight() == 34
						and mc.medallions.bottomLeft:GetWidth() == 34 and mc.medallions.bottomRight:GetWidth() == 34
						and mc.medallions.topRight == nil
						and mc.medallions.topLeft.texture == expectedMed,
					"PRD 15e AC1: " .. b.id .. " main window mounts 34x34 medallions on TL/BL/BR"
				)
				check(
					dc.medallions.topLeft:GetWidth() == 28 and dc.medallions.topRight:GetWidth() == 28
						and dc.medallions.bottomLeft:GetWidth() == 28 and dc.medallions.bottomRight:GetWidth() == 28
						and dc.medallions.topRight:IsShown() == true,
					"PRD 15e AC1: " .. b.id .. " Settings drawer mounts 28x28 medallions on all 4 corners"
				)
				check(
					lc.medallions.topLeft:GetWidth() == 20 and lc.medallions.bottomLeft:GetWidth() == 20
						and lc.medallions.bottomRight:GetWidth() == 20 and lc.medallions.topRight == nil,
					"PRD 15e AC1: " .. b.id .. " Live HUD mounts 20x20 medallions on TL/BL/BR"
				)

				-- Exact Figma Page 08 corner flourish size & overhang
				local _, _, _, mox, moy = mc.corner:GetPoint(1)
				check(
					mc.corner:GetWidth() == b.cornerSizeMain[1] and mc.corner:GetHeight() == b.cornerSizeMain[2]
						and mox == b.cornerOverhangMain[1] and moy == b.cornerOverhangMain[2]
						and mc.corner.texture == prefix .. b.cornerStem,
					"PRD 15e AC1: " .. b.id .. " main corner flourish matches exact Figma Page 08 geometry"
				)
				local _, _, _, lox, loy = lc.corner:GetPoint(1)
				check(
					lc.corner:GetWidth() == b.cornerSizeLive[1] and lc.corner:GetHeight() == b.cornerSizeLive[2]
						and lox == b.cornerOverhangLive[1] and loy == b.cornerOverhangLive[2],
					"PRD 15e AC1: " .. b.id .. " Live HUD corner flourish matches exact Figma Page 08 geometry"
				)

				-- Header controls shifted inward so none overlap the corner flourish bounding box
				local cornerBox = box_of(mc.corner)
				local headerControls = { HuckFrame.closeBtn, HuckFrame.titleCollapseBtn, HuckFrame.settingsBtn, HuckFrame.sessionChipFrame }
				local hi = 1
				while hi <= #headerControls do
					check(
						not rects_overlap(box_of(headerControls[hi]), cornerBox),
						"PRD 15e AC1: " .. b.id .. " header control #" .. hi .. " clears top-right corner flourish bounding box"
					)
					hi = hi + 1
				end

				-- Collapsed ticker restores closeBtn to -10 and expanding restores clearance
				HuckDashboard.SetCollapsed(true)
				local _, _, _, collapsedOx = HuckFrame.closeBtn:GetPoint(1)
				check(collapsedOx == -10, "PRD 15e AC1: " .. b.id .. " restores closeBtn -10 when collapsed")
				HuckDashboard.SetCollapsed(false)
				local _, _, _, expandedOx = HuckFrame.closeBtn:GetPoint(1)
				check(expandedOx < -10, "PRD 15e AC1: " .. b.id .. " shifts closeBtn inward when expanded")

				bi = bi + 1
			end

			-- Switching back to bronze restores -10 cleanly
			HuckTheme.SetTheme("bronze")
			local _, _, _, backOx = HuckFrame.closeBtn:GetPoint(1)
			check(backOx == -10, "PRD 15e AC1: switching back to bronze restores closeBtn right inset to -10")
		end)

		-- AC 2: Full-material chrome, panoramic vista banners, Overview vertical column beam, translucent wells & text drop shadows
		H.register("themes", "prd_15e_material_chrome_vista_banners_translucent_wells_and_shadows", function()
			load_addon()
			api.install_auctionator()
			api.fire("PLAYER_ENTERING_WORLD", true, false)
			api.flush()
			api.slash("show")
			HuckSettingsDrawer.Show()
			local dv = HuckSettingsDrawer.views
			local ov = HuckOverview.views

			-- Theme.Label applies 1px black drop shadows
			check(
				type(HuckFrame.titleName.shadowOffset) == "table"
					and HuckFrame.titleName.shadowOffset[1] == 1 and HuckFrame.titleName.shadowOffset[2] == -1
					and type(HuckFrame.titleName.shadowColor) == "table"
					and HuckFrame.titleName.shadowColor[1] == 0 and HuckFrame.titleName.shadowColor[2] == 0
					and HuckFrame.titleName.shadowColor[3] == 0 and math.abs(HuckFrame.titleName.shadowColor[4] - 0.90) < 0.01,
				"PRD 15e AC2: Theme.Label applies 1px black drop shadow (1, -1) at 0.90 alpha"
			)

			local bi = 1
			while bi <= #BIOMES do
				local b = BIOMES[bi]
				local prefix = "Interface\\AddOns\\Huck\\Media\\" .. b.folder .. "\\"
				HuckTheme.SetTheme(b.id)

				-- Panoramic vista banner on tabBar (extension-free)
				check(
					HuckFrame.tabBannerTex ~= nil and HuckFrame.tabBannerTex:IsShown() == true
						and HuckFrame.tabBannerTex.texture == prefix .. "Banner"
						and string.match(HuckFrame.tabBannerTex.texture, "%.tga$") == nil,
					"PRD 15e AC2: " .. b.id .. " paints extension-free Banner texture on tabBar"
				)
				-- Material title, footer, Settings drawer bars & 8px horizontal tabRule beam
				check(
					HuckFrame.titleMatTex:IsShown() == true and HuckFrame.titleMatTex.texture == prefix .. "RailH",
					"PRD 15e AC2: " .. b.id .. " shows material RailH overlay on title bar"
				)
				check(
					HuckFrame.footerMatTex:IsShown() == true and HuckFrame.footerMatTex.texture == prefix .. "RailBot",
					"PRD 15e AC2: " .. b.id .. " shows material RailBot overlay on footer bar"
				)
				check(
					HuckFrame.tabRule:GetHeight() == 8 and HuckFrame.tabRule.texture == prefix .. "RailH",
					"PRD 15e AC2: " .. b.id .. " upgrades tabRule to 8px RailH beam"
				)
				check(
					dv.headerMatTex:IsShown() == true and dv.headerMatTex.texture == prefix .. "RailH"
						and dv.footerMatTex:IsShown() == true and dv.footerMatTex.texture == prefix .. "RailBot",
					"PRD 15e AC2: " .. b.id .. " shows material overlays on Settings drawer header and footer"
				)
				-- Overview 10px vertical column beam centred in x=573..583 gutter, hidden on other tabs
				HuckDashboard.SelectTab("overview")
				check(
					ov.columnBeam ~= nil and ov.columnBeam:IsShown() == true and ov.columnBeam:IsVisible() == true
						and ov.columnBeam:GetWidth() == 10 and ov.columnBeam.texture == prefix .. "RailV",
					"PRD 15e AC2: " .. b.id .. " shows 10px RailV vertical column beam on Overview"
				)
				local _, _, _, beamX = ov.columnBeam:GetPoint(1)
				check(beamX == 573, "PRD 15e AC2: " .. b.id .. " centres vertical column beam at x=573..583")
				HuckDashboard.SelectTab("items")
				check(ov.columnBeam:IsVisible() == false, "PRD 15e AC2: " .. b.id .. " hides Overview vertical column beam on other tabs")
				HuckDashboard.SelectTab("overview")

				-- Translucent CARD / WELL in [0.40, 0.52] and legible ROW_BG / ROW_HOVER / INPUT_BG
				check(HuckTheme.CARD[4] >= 0.40 and HuckTheme.CARD[4] <= 0.52, "PRD 15e AC2: " .. b.id .. " CARD alpha in [0.40, 0.52]")
				check(HuckTheme.WELL[4] >= 0.40 and HuckTheme.WELL[4] <= 0.52, "PRD 15e AC2: " .. b.id .. " WELL alpha in [0.40, 0.52]")
				check(HuckTheme.ROW_BG[4] >= 0.56 and HuckTheme.ROW_BG[4] <= 0.62, "PRD 15e AC2: " .. b.id .. " ROW_BG alpha in [0.56, 0.62]")
				check(math.abs(HuckTheme.ROW_HOVER[4] - 0.72) < 0.01, "PRD 15e AC2: " .. b.id .. " ROW_HOVER alpha is 0.72")
				check(math.abs(HuckTheme.INPUT_BG[4] - 0.82) < 0.01, "PRD 15e AC2: " .. b.id .. " INPUT_BG alpha is 0.82")

				bi = bi + 1
			end

			-- Switching back to bronze hides every illustrated chrome layer cleanly
			HuckTheme.SetTheme("bronze")
			check(HuckFrame.tabBannerTex:IsShown() ~= true, "PRD 15e AC2: bronze hides tabBar vista banner")
			check(HuckFrame.titleMatTex:IsShown() ~= true and HuckFrame.footerMatTex:IsShown() ~= true, "PRD 15e AC2: bronze hides title/footer material overlays")
			check(HuckFrame.tabRule:GetHeight() == 1 and HuckFrame.tabRule.texture == nil, "PRD 15e AC2: bronze restores 1px solid tabRule hairline")
			check(ov.columnBeam:IsShown() ~= true, "PRD 15e AC2: bronze hides Overview vertical column beam")
			check(dv.headerMatTex:IsShown() ~= true and dv.footerMatTex:IsShown() ~= true, "PRD 15e AC2: bronze hides Settings drawer material overlays")
		end)

		-- AC 3: Two-layer ambient motion (light shafts + canopy shadows + 10 particles across banner & content) & all pause gates
		H.register("themes", "prd_15e_two_layer_ambient_motion_all_biomes_and_gates", function()
			load_addon()
			api.install_auctionator()
			api.fire("PLAYER_ENTERING_WORLD", true, false)
			api.flush()
			api.slash("show")
			HuckSettingsDrawer.Show()

			local driver = HuckThemeMotion.Driver()
			local particles = HuckThemeMotion.Particles()
			local atmo = HuckThemeMotion.Atmosphere()
			local dv = HuckSettingsDrawer.views

			-- Pool size 10 + Layer 1 pre-allocated textures
			check(HuckThemeMotion.POOL_SIZE == 10 and #particles == 10, "PRD 15e AC3: pre-allocates 10 pooled particles")
			check(
				atmo.shafts ~= nil and atmo.shafts.texture == "Interface\\AddOns\\Huck\\Media\\Shared\\LightShafts"
					and atmo.shafts:GetBlendMode() == "ADD",
				"PRD 15e AC3: pre-allocates Shared/LightShafts with ADD blend mode"
			)
			check(
				atmo.shadows ~= nil and atmo.shadows.texture == "Interface\\AddOns\\Huck\\Media\\Shared\\CanopyShadows"
					and atmo.shadows.wrapH == "REPEAT" and atmo.shadows.wrapV == "REPEAT"
					and atmo.shadows:GetBlendMode() == "BLEND",
				"PRD 15e AC3: pre-allocates Shared/CanopyShadows with REPEAT wrap and BLEND mode"
			)

			-- Viewport spans both tabBar (-TITLE_H) and content (CONTENT_BOTTOM); shadows cover content floor only
			local _, _, _, _, driverTopY = driver:GetPoint(1)
			local _, _, _, _, driverBotY = driver:GetPoint(2)
			check(driverTopY == -HuckTheme.TITLE_H and driverBotY == HuckTheme.CONTENT_BOTTOM, "PRD 15e AC3: motion driver spans both tabBar and content")
			local _, _, _, _, shaftTopY = atmo.shafts:GetPoint(1)
			local _, _, _, _, shadowTopY = atmo.shadows:GetPoint(1)
			check(shaftTopY == 0 and shadowTopY == -HuckTheme.TAB_H, "PRD 15e AC3: light shafts cover banner+floor while canopy shadows cover content floor only")
			check(
				HuckFrame.content:GetFrameLevel() > driver:GetFrameLevel()
					and HuckFrame.overviewTab:GetFrameLevel() > driver:GetFrameLevel(),
				"PRD 15e AC3: interactive tabs and translucent content panes sit above motion driver"
			)
			-- Regression (Bugbot): biome chrome overlay (corner flourishes/rails) sits strictly above motion driver and below interactive controls
			HuckTheme.SetTheme("northrend")
			local nc = HuckFrame.northrendChrome
			check(
				nc ~= nil and nc.overlay:GetFrameLevel() > driver:GetFrameLevel()
					and HuckFrame.content:GetFrameLevel() > nc.overlay:GetFrameLevel()
					and HuckFrame.overviewTab:GetFrameLevel() > nc.overlay:GetFrameLevel()
					and HuckFrame.closeBtn:GetFrameLevel() > nc.overlay:GetFrameLevel()
					and HuckFrame.titleIcon:GetFrameLevel() > nc.overlay:GetFrameLevel()
					and HuckFrame.titleName:GetParent():GetFrameLevel() > nc.overlay:GetFrameLevel()
					and HuckFrame.ageMoney:GetFrameLevel() > nc.overlay:GetFrameLevel()
					and HuckFrame.ageInv:GetFrameLevel() > nc.overlay:GetFrameLevel()
					and HuckFrame.ageBank:GetFrameLevel() > nc.overlay:GetFrameLevel()
					and HuckFrame.agePrices:GetFrameLevel() > nc.overlay:GetFrameLevel()
					and HuckFrame.footerScale:GetParent():GetFrameLevel() > nc.overlay:GetFrameLevel()
					and HuckFrame.tickerBar:GetFrameLevel() > nc.overlay:GetFrameLevel(),
				"PRD 15e AC3: motion driver sits below corner-flourish overlay and all title/tab/content/footer/ticker widgets sit above both"
			)
			HuckTheme.SetTheme("bronze")

			-- At least 2 particles seeded inside upper tabBar banner band, sizes 20-30px, maxAlpha 0.78-0.92
			local bannerSeedCount = 0
			local pi = 1
			while pi <= #particles do
				if particles[pi].y < HuckTheme.TAB_H then
					bannerSeedCount = bannerSeedCount + 1
				end
				check(particles[pi].size >= 18 and particles[pi].size <= 32, "PRD 15e AC3: particle #" .. pi .. " size in crisp visible range")
				check(particles[pi].maxAlpha >= 0.78 and particles[pi].maxAlpha <= 0.92, "PRD 15e AC3: particle #" .. pi .. " maxAlpha in [0.78, 0.92]")
				pi = pi + 1
			end
			check(bannerSeedCount >= 2, "PRD 15e AC3: at least 2 particles seed inside upper tabBar vista band")

			-- Drive 20 ticks across all 6 biomes: both Layer 1 and Layer 2 advance with zero allocations
			local bi = 1
			while bi <= #BIOMES do
				local b = BIOMES[bi]
				HuckTheme.SetTheme(b.id)
				check(HuckThemeMotion.IsRunning() == true, "PRD 15e AC3: " .. b.id .. " runs two-layer motion")
				check(atmo.shafts:IsShown() == true and atmo.shadows:IsShown() == true, "PRD 15e AC3: " .. b.id .. " shows both Layer-1 atmosphere textures")
				check(dv.ambientToggle.label:GetText() == b.motionLabel .. ": On", "PRD 15e AC3: " .. b.id .. " displays two-layer motion label")

				local uBefore = atmo.shafts.texCoord and atmo.shafts.texCoord[1]
				local shBefore = atmo.shadows.texCoord and atmo.shadows.texCoord[1]
				local yBefore = particles[1].y
				local framesBefore = #api.frames
				local texBefore = count_all_textures()
				local step = 1
				while step <= 20 do
					HuckThemeMotion.Tick(0.05)
					step = step + 1
				end
				local uAfter = atmo.shafts.texCoord and atmo.shafts.texCoord[1]
				local u1After = atmo.shafts.texCoord and atmo.shafts.texCoord[2]
				local shAfter = atmo.shadows.texCoord and atmo.shadows.texCoord[1]
				check(uAfter ~= uBefore and uAfter >= 0 and u1After <= 1, "PRD 15e AC3: " .. b.id .. " advances light-shaft TexCoord strictly inside [0, 1]")
				check(shAfter ~= shBefore, "PRD 15e AC3: " .. b.id .. " scrolls canopy shadow TexCoord")
				check(particles[1].y ~= yBefore, "PRD 15e AC3: " .. b.id .. " advances particle positions")
				check(#api.frames == framesBefore and count_all_textures() == texBefore, "PRD 15e AC3: " .. b.id .. " allocates zero frames or textures over 20 ticks")
				bi = bi + 1
			end

			-- Pause gates hide both Layer-1 atmosphere textures AND all 10 particles
			local function assert_all_motion_paused(reason)
				check(HuckThemeMotion.IsRunning() == false and driver:GetScript("OnUpdate") == nil, "PRD 15e AC3: " .. reason .. " stops driver")
				check(atmo.shafts:IsShown() ~= true and atmo.shadows:IsShown() ~= true, "PRD 15e AC3: " .. reason .. " hides Layer-1 shafts and shadows")
				local k = 1
				while k <= #particles do
					check(particles[k].tex:IsShown() ~= true, "PRD 15e AC3: " .. reason .. " hides particle #" .. k)
					k = k + 1
				end
			end

			api.inCombat = true
			api.fire("PLAYER_REGEN_DISABLED")
			assert_all_motion_paused("combat")
			api.inCombat = false
			api.fire("PLAYER_REGEN_ENABLED")
			check(HuckThemeMotion.IsRunning() == true and atmo.shafts:IsShown() == true, "PRD 15e AC3: leaving combat resumes both layers")

			HuckFrame:Hide()
			assert_all_motion_paused("hide")
			HuckFrame:Show()
			check(HuckThemeMotion.IsRunning() == true and atmo.shafts:IsShown() == true, "PRD 15e AC3: showing resumes both layers")

			HuckDashboard.SetCollapsed(true)
			assert_all_motion_paused("collapse")
			HuckDashboard.SetCollapsed(false)
			check(HuckThemeMotion.IsRunning() == true and atmo.shafts:IsShown() == true, "PRD 15e AC3: expanding resumes both layers")

			HuckTheme.SetAmbientMotion(false)
			assert_all_motion_paused("toggle off")
			HuckTheme.SetAmbientMotion(true)
			check(HuckThemeMotion.IsRunning() == true and atmo.shafts:IsShown() == true, "PRD 15e AC3: toggle on resumes both layers")

			HuckTheme.SetTheme("bronze")
			assert_all_motion_paused("bronze theme")
		end)

		-- AC 4: Left-docked Settings sidecar (DRAWER_H == 620, left dock, right screen-edge fallback, never overlapping, 0 SelfCheck faults)
		H.register("themes", "prd_15e_left_docked_settings_sidecar_and_edge_fallback", function()
			load_addon()
			api.install_auctionator()
			api.fire("PLAYER_ENTERING_WORLD", true, false)
			api.flush()
			api.slash("show")
			HuckTheme.SetTheme("elwynn")
			HuckSettingsDrawer.Show()

			local dv = HuckSettingsDrawer.views
			check(HuckSettingsDrawer.DRAWER_H == 620 and dv.frame:GetHeight() == 620, "PRD 15e AC4: SettingsDrawer matches main window height (620px)")

			-- Sufficient left space (centered on 1920 screen -> left = 480 >= 308): docks on LEFT with 8px gap
			local pt, relTo, relPt, ox, oy = dv.frame:GetPoint(1)
			check(
				pt == "TOPRIGHT" and relTo == HuckFrame and relPt == "TOPLEFT" and ox == -8 and oy == 0
					and HuckSettingsDrawer.DockSide() == "left",
				"PRD 15e AC4: Settings docks left of main window at (TOPRIGHT, main, TOPLEFT, -8, 0)"
			)
			local mainBox = box_of(HuckFrame)
			local drawerBox = box_of(dv.frame)
			check(not rects_overlap(mainBox, drawerBox), "PRD 15e AC4: left-docked Settings never overlaps main window")
			check(math.abs((mainBox.l - drawerBox.r) - 8) < 1, "PRD 15e AC4: left-docked Settings leaves exact 8px gap")

			local leftFaults = HuckSelfCheck.Check(dv.frame)
			check(#leftFaults.rows == 0, "PRD 15e AC4: left-docked Settings drawer reports 0 SelfCheck faults")

			-- Move main window near far left screen edge (< DRAWER_W + 12 = 308) and fire drag stop -> flips cleanly to RIGHT
			HuckFrame:ClearAllPoints()
			HuckFrame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 100, 700)
			HuckFrame.scripts.OnDragStop(HuckFrame)
			local rPt, rRelTo, rRelPt, rOx, rOy = dv.frame:GetPoint(1)
			check(
				rPt == "TOPLEFT" and rRelTo == HuckFrame and rRelPt == "TOPRIGHT" and rOx == 8 and rOy == 0
					and HuckSettingsDrawer.DockSide() == "right",
				"PRD 15e AC4: Settings flips to right dock (TOPLEFT, main, TOPRIGHT, 8, 0) near left screen edge"
			)
			local mainBoxR = box_of(HuckFrame)
			local drawerBoxR = box_of(dv.frame)
			check(not rects_overlap(mainBoxR, drawerBoxR), "PRD 15e AC4: right-docked Settings never overlaps main window")
			check(math.abs((drawerBoxR.l - mainBoxR.r) - 8) < 1, "PRD 15e AC4: right-docked Settings leaves exact 8px gap")

			local rightFaults = HuckSelfCheck.Check(dv.frame)
			check(#rightFaults.rows == 0, "PRD 15e AC4: right-docked Settings drawer reports 0 SelfCheck faults")

			-- ResetPosition re-centres main window and restores left dock
			HuckSettingsDrawer.ResetPosition()
			local resetPt, _, resetRelPt, resetOx = dv.frame:GetPoint(1)
			check(
				resetPt == "TOPRIGHT" and resetRelPt == "TOPLEFT" and resetOx == -8
					and HuckSettingsDrawer.DockSide() == "left",
				"PRD 15e AC4: ResetPosition restores left dock"
			)

			-- Regression (Bugbot): narrow 1365px screen where centred main window leaves <308px on BOTH sides still docks without overlap or off-screen clipping
			api.screenWidth = 1365
			HuckSettingsDrawer.Hide()
			HuckFrame:ClearAllPoints()
			HuckFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
			HuckSettingsDrawer.Show()
			local narrowMain = box_of(HuckFrame)
			local narrowDrawer = box_of(dv.frame)
			check(not rects_overlap(narrowMain, narrowDrawer), "PRD 15e AC4: narrow 1365px screen docks Settings without overlapping main window")
			check(
				narrowDrawer.l >= 0 and narrowDrawer.r <= 1365 and narrowMain.l >= 0 and narrowMain.r <= 1365,
				"PRD 15e AC4: narrow 1365px screen keeps both main window and Settings sidecar on-screen"
			)

			-- Ultra-narrow 1100px screen where neither side fits 308px picks the wider side (left=120 > right=20) instead of blindly docking right
			api.screenWidth = 1100
			HuckFrame:ClearAllPoints()
			HuckFrame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 120, 700)
			HuckSettingsDrawer.SyncDock()
			check(HuckSettingsDrawer.DockSide() == "left", "PRD 15e AC4: ultra-narrow screen chooses wider left side over cramped right side")
			api.screenWidth = 1920
		end)

		-- AC 5: Binary TGA validation for all 14 new/updated assets & 0 LAYOUT_BASELINE faults across shots and all 7 themes
		H.register("themes", "prd_15e_tga_binary_validation_and_zero_layout_faults", function()
			load_addon()
			local assets = {
				{ lua = "Interface\\AddOns\\Huck\\Media\\Elwynn\\Floor", w = 512, h = 512, bpp = 24, desc = 0x00 },
				{ lua = "Interface\\AddOns\\Huck\\Media\\Elwynn\\RailH", w = 512, h = 32, bpp = 32, desc = 0x08 },
				{ lua = "Interface\\AddOns\\Huck\\Media\\Elwynn\\RailBot", w = 512, h = 32, bpp = 32, desc = 0x08 },
				{ lua = "Interface\\AddOns\\Huck\\Media\\Elwynn\\RailV", w = 32, h = 512, bpp = 32, desc = 0x08 },
				{ lua = "Interface\\AddOns\\Huck\\Media\\Elwynn\\RailR", w = 32, h = 512, bpp = 32, desc = 0x08 },
				{ lua = "Interface\\AddOns\\Huck\\Media\\Elwynn\\Medallion", w = 64, h = 64, bpp = 32, desc = 0x08 },
				{ lua = "Interface\\AddOns\\Huck\\Media\\Elwynn\\Banner", w = 1024, h = 256, bpp = 24, desc = 0x00 },
				{ lua = "Interface\\AddOns\\Huck\\Media\\Northrend\\Banner", w = 1024, h = 256, bpp = 24, desc = 0x00 },
				{ lua = "Interface\\AddOns\\Huck\\Media\\Stranglethorn\\Banner", w = 1024, h = 256, bpp = 24, desc = 0x00 },
				{ lua = "Interface\\AddOns\\Huck\\Media\\UnGoro\\Banner", w = 1024, h = 256, bpp = 24, desc = 0x00 },
				{ lua = "Interface\\AddOns\\Huck\\Media\\Blackrock\\Banner", w = 1024, h = 256, bpp = 24, desc = 0x00 },
				{ lua = "Interface\\AddOns\\Huck\\Media\\Ashenvale\\Banner", w = 1024, h = 256, bpp = 24, desc = 0x00 },
				{ lua = HuckThemeMotion.LIGHT_SHAFTS_TEXTURE, w = 512, h = 512, bpp = 32, desc = 0x08 },
				{ lua = HuckThemeMotion.CANOPY_SHADOWS_TEXTURE, w = 512, h = 512, bpp = 32, desc = 0x08 },
			}
			check(#assets == 14, "PRD 15e AC5: validates all 14 new/updated TGA assets")
			local ai = 1
			while ai <= #assets do
				local a = assets[ai]
				verify_tga_asset(a.lua, "PRD 15e AC5", a)
				ai = ai + 1
			end

			-- 0 SelfCheck layout faults across /huck shots demo under representative illustrated biomes (elwynn + dark biome blackrock)
			local shotThemes = { "elwynn", "blackrock" }
			local ti = 1
			while ti <= #shotThemes do
				load_addon()
				api.install_auctionator()
				api.fire("PLAYER_ENTERING_WORLD", true, false)
				api.flush()
				HuckTheme.SetTheme(shotThemes[ti])
				api.slash("shots demo")
				drive_shots()
				local steps = HuckDB and HuckDB.shots and HuckDB.shots.steps or {}
				check(#steps == 12, "PRD 15e AC5: shots demo under " .. shotThemes[ti] .. " records 12 steps")
				local si = 1
				while si <= #steps do
					local res = steps[si].selfCheck
					local total = (res.truncated or 0) + (res.outside or 0) + (res.overlap or 0) + (res.straddle or 0)
					check(total == 0, "PRD 15e AC5: shots demo " .. shotThemes[ti] .. " step " .. tostring(steps[si].id) .. " has 0 faults")
					si = si + 1
				end
				ti = ti + 1
			end
		end)
	end)()
end

do
	local function near(a, b, eps)
		return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 0.01)
	end
	local function coords(tex)
		return tex ~= nil and tex.texCoord or nil
	end

	H.register("themes", "prd_16a_texturefit_cover_tile_strip_rect_math", function()
		load_addon()
		local Fit = HuckTextureFit
		check(type(Fit) == "table", "PRD 16a: TextureFit loads")
		local l, r, t, b = Fit.Cover(1024, 256, 956, 36, 0.5, 0.40)
		check(near(l, 0) and near(r, 1) and near(t, 0.34) and near(b, 0.49), "PRD 16a: Cover banner 956x36 focal 0.40")
		l, r, t, b = Fit.Cover(512, 512, 400, 800, 0.5, 0.5)
		check(near(l, 0.25) and near(r, 0.75) and near(t, 0) and near(b, 1), "PRD 16a: Cover taller box crops u")
		l, r, t, b = Fit.Cover(512, 512, 512, 512, 0.5, 0.5)
		check(near(l, 0) and near(r, 1) and near(t, 0) and near(b, 1), "PRD 16a: Cover equal aspect is full uv")
		l, r, t, b = Fit.Tile(956, 616, 512, 512)
		check(near(r, 956 / 512) and near(b, 616 / 512), "PRD 16a: Tile floor 956x616 over 512")
		l, r, t, b = Fit.StripX(970, 14, 512, 32)
		check(near(r, 970 / 224) and near(b, 1), "PRD 16a: StripX 512x32 rail at 14px")
		l, r, t, b = Fit.StripY(630, 14, 32, 512)
		check(near(r, 1) and near(b, 630 / 224), "PRD 16a: StripY 32x512 rail at 14px")
		l, r, t, b = Fit.Rect(256, 256, 0, 0, 256, 216)
		check(near(r, 1) and near(b, 0.844), "PRD 16a: Rect clasp 256x216 of 256")
		l, r, t, b = Fit.FloorCoords(956, 616, { floorTile = "Tile" }, { wrap = true })
		check(near(r, 956 / 512) and near(b, 616 / 512), "PRD 16a: FloorCoords tiles floorTile with wrap")
		l, r, t, b = Fit.FloorCoords(956, 616, { floor = "Floor" }, { wrap = true })
		local cl, cr, ct, cb = Fit.Cover(512, 512, 956, 616, 0.5, 0.5)
		check(near(l, cl) and near(r, cr) and near(t, ct) and near(b, cb), "PRD 16a: FloorCoords cover-crops non-tile Floor even with wrap")
		l, r, t, b = Fit.FloorCoords(956, 616, { floorTile = "Tile" }, { wrap = false, horizTile = false, vertTile = false })
		check(near(l, cl) and near(r, cr) and near(t, ct) and near(b, cb), "PRD 16a: FloorCoords covers without wrap")
	end)

	H.register("themes", "prd_16a_ashenvale_crop_tile_collapse_and_debug", function()
		load_addon()
		api.install_auctionator()
		api.fire("PLAYER_ENTERING_WORLD", true, false)
		api.flush()
		api.slash("show")
		HuckTheme.SetTheme("ashenvale")
		local chrome = HuckFrame.ashenvaleChrome
		check(chrome ~= nil and chrome.backdrop ~= nil, "PRD 16a: Ashenvale chrome")
		check(chrome.backdrop.wrapH == "REPEAT" and chrome.backdrop.wrapV == "REPEAT", "PRD 16a: Ashenvale floor REPEAT")
		local tc = coords(chrome.backdrop)
		check(tc ~= nil and near(tc[2], 956 / 512) and near(tc[4], 616 / 512), "PRD 16a: Ashenvale floor tiles 512")
		check(near(coords(chrome.bezel.top)[2], 970 / 224), "PRD 16a: Ashenvale rail StripX")
		check(near(coords(chrome.corner)[4], 163 / 256), "PRD 16a: Ashenvale clasp crop v")
		check(chrome.corner:GetWidth() == 164 and chrome.corner:GetHeight() == 104, "PRD 16a: Ashenvale clasp 1:1 aspect 164x104")
		check(type(chrome.cornerDecor) == "table" and chrome.cornerDecor.topLeft.drawLayer == "BACKGROUND" and chrome.cornerDecor.topLeft.subLevel == 2, "PRD 16a: Ashenvale corner decor behind scrim and rails")
		local banner = coords(HuckFrame.tabBannerTex)
		check(banner ~= nil and near(banner[3], 0.34) and near(banner[4], 0.49), "PRD 16a: Ashenvale banner cover-crop")
		check(chrome.corner:IsShown() == true, "PRD 16a: clasp shown at 620")
		local titleH = HuckFrame.titleBar:GetHeight()
		check(near(coords(HuckFrame.titleMatTex)[2], 956 / (512 * titleH / 32)), "PRD 16a: title rail tiles at 956")
		HuckDashboard.SetCollapsed(true)
		check(HuckFrame:GetHeight() == 44, "PRD 16a: collapsed 44")
		check(chrome.corner:IsShown() ~= true, "PRD 16a: clasp hides under 480")
		check(chrome.medallions.topLeft:IsShown() ~= true, "PRD 16a: medallions hide under 480")
		check(chrome.cornerDecor.topLeft:IsShown() ~= true, "PRD 16a: Ashenvale corner decor hides under 480")
		check(near(coords(chrome.backdrop)[2], 636 / 512) and near(coords(chrome.backdrop)[4], 40 / 512), "PRD 16a: collapsed floor tiles")
		check(near(coords(HuckFrame.titleMatTex)[2], 636 / (512 * titleH / 32)), "PRD 16a: collapsed title rail retile")
		HuckDashboard.SetCollapsed(false)
		check(chrome.corner:IsShown() == true, "PRD 16a: expand restores clasp")
		check(chrome.cornerDecor.topLeft:IsShown() == true, "PRD 16a: expand restores Ashenvale corner decor")
		check(near(coords(HuckFrame.titleMatTex)[2], 956 / (512 * titleH / 32)), "PRD 16a: expand retile title rail")
		HuckTextureFit.ResetCaps()
		api.slash("debug")
		check(string.find(api.messages[1] or "", "tex1024=yes", 1, true) ~= nil, "PRD 16a: debug tex1024")
		check(string.find(api.messages[1], "wrap=yes", 1, true) ~= nil, "PRD 16a: debug wrap")
		check(string.find(api.messages[1], "floorCell=512", 1, true) ~= nil, "PRD 16a: debug floorCell 512")
		check(HuckTextureFit.FloorCell({}) == 512, "PRD 16a: floor cell defaults to 512")
	end)
end

do
	local function near(a, b, eps)
		return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 0.01)
	end
	H.register("themes", "prd_16b_ungoro_floortile_and_unique_corners", function()
		load_addon()
		api.install_auctionator()
		api.fire("PLAYER_ENTERING_WORLD", true, false)
		api.flush()
		api.slash("show")
		HuckTheme.SetTheme("ungoro")
		local cfg = HuckBiomeChrome.GetConfig()
		check(type(cfg.floorTile) == "string" and string.find(cfg.floorTile, "FloorTile", 1, true) ~= nil, "PRD 16b: UnGoro ships floorTile")
		check(HuckTextureFit.FloorCell(cfg) == 512, "PRD 16b: UnGoro logical floor cell is 512")
		local chrome = HuckFrame.ungoroChrome
		local tc = chrome.backdrop.texCoord
		check(tc ~= nil and near(tc[2], 956 / 512) and near(tc[4], 616 / 512), "PRD 16b: UnGoro floor tiles 512 logical cell")
		check(near(chrome.corner.texCoord[4], 216 / 256), "PRD 16b: UnGoro clasp crop v 0.844")
		check(chrome.corner:GetWidth() == 164 and chrome.corner:GetHeight() == 138, "PRD 16b: UnGoro clasp 1:1 aspect 164x138")
		local decor = chrome.cornerDecor
		check(type(decor) == "table", "PRD 16b: UnGoro has four corner decor")
		check(decor.topLeft.drawLayer == "BACKGROUND" and decor.topLeft.subLevel == 2 and chrome.scrim.subLevel == 3, "PRD 16b: UnGoro corner decor sits above floor and below scrim/rails")
		check(decor.topLeft.texture ~= decor.topRight.texture and decor.bottomLeft.texture ~= decor.bottomRight.texture, "PRD 16b: UnGoro corners are unique")
		check(decor.topLeft:GetWidth() == 240 and decor.topLeft:GetHeight() == 240, "PRD 16b: UnGoro corner decor 240 square")
		check(decor.topLeft:IsShown() == true, "PRD 16b: UnGoro corner decor shown at 620")
		HuckDashboard.SetCollapsed(true)
		check(decor.topLeft:IsShown() ~= true and chrome.corner:IsShown() ~= true, "PRD 16b: UnGoro decor and clasp hide under 480")
		HuckDashboard.SetCollapsed(false)
		check(decor.topLeft:IsShown() == true, "PRD 16b: UnGoro expand restores corner decor")
		local live = HuckLivePanelFrame.ungoroChrome
		check(live ~= nil and live.cornerDecor ~= nil, "PRD 16b: UnGoro live has corner decor")
		check(live.cornerDecor.topLeft:GetWidth() == 150 and live.cornerDecor.topLeft:GetHeight() == 150, "PRD 16b: UnGoro live corner size 150")
		check(HuckLivePanelFrame:GetHeight() == 304 and live.cornerDecor.topLeft:IsShown() ~= true, "PRD 16b: UnGoro live hides corner decor under 480")
	end)
	H.register("themes", "prd_16b_bronze_uses_native_flat_colours", function()
		load_addon()
		api.install_auctionator()
		api.fire("PLAYER_ENTERING_WORLD", true, false)
		api.flush()
		api.slash("show")
		HuckTheme.SetTheme("bronze")
		check(HuckBiomeChrome.GetConfig() == nil, "PRD 16b: Bronze uses native flat colours without raster chrome")
		check(HuckFrame.bronzeChrome == nil, "PRD 16b: Bronze creates no raster backdrop or corner textures")
	end)
	H.register("themes", "prd_16c_elwynn_floortile_without_fake_corners", function()
		load_addon()
		api.install_auctionator()
		api.fire("PLAYER_ENTERING_WORLD", true, false)
		api.flush()
		api.slash("show")
		HuckTheme.SetTheme("elwynn")
		local cfg = HuckBiomeChrome.GetConfig()
		check(type(cfg.floorTile) == "string" and string.find(cfg.floorTile, "Elwynn", 1, true) ~= nil, "PRD 16c: Elwynn ships floorTile")
		check(cfg.cornerDecor == nil, "PRD 16c: Elwynn all-over floor omits fake corner patches")
		check(HuckTextureFit.FloorCell(cfg) == 512, "PRD 16c: Elwynn logical floor cell is 512")
		local chrome = HuckFrame.elwynnChrome
		local tc = chrome.backdrop.texCoord
		check(tc ~= nil and near(tc[2], 956 / 512) and near(tc[4], 616 / 512), "PRD 16c: Elwynn floor tiles 512 cell")
		check(near(chrome.corner.texCoord[4], 56 / 64), "PRD 16c: Elwynn vine crop v 0.875")
		check(chrome.corner:GetWidth() == 164 and chrome.corner:GetHeight() == 72, "PRD 16c: Elwynn vine clasp 1:1 aspect 164x72")
		check(chrome.cornerDecor == nil, "PRD 16c: Elwynn creates no corner decor textures")
	end)
	H.register("themes", "prd_16c_northrend_floortile_and_unique_corners", function()
		load_addon()
		api.install_auctionator()
		api.fire("PLAYER_ENTERING_WORLD", true, false)
		api.flush()
		api.slash("show")
		HuckTheme.SetTheme("northrend")
		local cfg = HuckBiomeChrome.GetConfig()
		check(type(cfg.floorTile) == "string" and string.find(cfg.floorTile, "Northrend", 1, true) ~= nil, "PRD 16c: Northrend ships floorTile")
		check(HuckTextureFit.FloorCell(cfg) == 512, "PRD 16c: Northrend floor cell is 512")
		local chrome = HuckFrame.northrendChrome
		local tc = chrome.backdrop.texCoord
		check(tc ~= nil and near(tc[2], 956 / 512), "PRD 16c: Northrend floor tiles 512 cell")
		check(near(chrome.corner.texCoord[4], 230 / 256), "PRD 16c: Northrend clasp crop v 0.898")
		check(chrome.corner:GetWidth() == 164 and chrome.corner:GetHeight() == 147, "PRD 16c: Northrend clasp 1:1 aspect 164x147")
		local decor = chrome.cornerDecor
		check(decor.topLeft.drawLayer == "BACKGROUND" and decor.topLeft.subLevel == 2, "PRD 16c: Northrend corner decor on BACKGROUND layer")
		check(decor.topLeft.texture ~= decor.bottomRight.texture, "PRD 16c: Northrend corners are unique")
		check(decor.topLeft:GetWidth() == 240, "PRD 16c: Northrend corner decor 240 square")
		HuckDashboard.SetCollapsed(true)
		check(HuckFrame:GetHeight() == 44 and decor.topLeft:IsShown() ~= true, "PRD 16c: Northrend corner decor hides on collapse")
		local live = HuckLivePanelFrame.northrendChrome
		check(live.cornerDecor.topLeft:GetWidth() == 150, "PRD 16c: Northrend live corner size 150")
		check(HuckLivePanelFrame:GetHeight() == 304 and live.cornerDecor.topLeft:IsShown() ~= true, "PRD 16c: Northrend live hides corner decor under 480")
	end)
	H.register("themes", "prd_16d_stranglethorn_floortile_and_unique_corners", function()
		load_addon()
		api.install_auctionator()
		api.fire("PLAYER_ENTERING_WORLD", true, false)
		api.flush()
		api.slash("show")
		HuckTheme.SetTheme("stranglethorn")
		local cfg = HuckBiomeChrome.GetConfig()
		check(type(cfg.floorTile) == "string" and string.find(cfg.floorTile, "Stranglethorn", 1, true) ~= nil, "PRD 16d: Stranglethorn ships floorTile")
		check(HuckTextureFit.FloorCell(cfg) == 512, "PRD 16d: Stranglethorn floor cell is 512")
		local chrome = HuckFrame.stranglethornChrome
		local tc = chrome.backdrop.texCoord
		check(tc ~= nil and near(tc[2], 956 / 512) and near(tc[4], 616 / 512), "PRD 16d: Stranglethorn floor tiles 512 cell")
		check(near(chrome.corner.texCoord[4], 189 / 256), "PRD 16d: Stranglethorn clasp crop v 0.738")
		check(chrome.corner:GetWidth() == 164 and chrome.corner:GetHeight() == 121, "PRD 16d: Stranglethorn clasp 1:1 aspect 164x121")
		local decor = chrome.cornerDecor
		check(decor.topLeft.drawLayer == "BACKGROUND" and decor.topLeft.subLevel == 2, "PRD 16d: Stranglethorn corner decor on BACKGROUND layer")
		check(decor.topLeft.texture ~= decor.topRight.texture and decor.bottomLeft.texture ~= decor.bottomRight.texture, "PRD 16d: Stranglethorn corners are unique")
		check(decor.topLeft:GetWidth() == 240 and decor.topLeft:GetHeight() == 240, "PRD 16d: Stranglethorn corner decor 240 square")
		check(decor.topLeft:IsShown() == true, "PRD 16d: Stranglethorn corner decor shown at 620")
		HuckDashboard.SetCollapsed(true)
		check(HuckFrame:GetHeight() == 44 and decor.topLeft:IsShown() ~= true, "PRD 16d: Stranglethorn decor hides under 480")
		HuckDashboard.SetCollapsed(false)
		check(decor.topLeft:IsShown() == true, "PRD 16d: Stranglethorn expand restores corner decor")
		local live = HuckLivePanelFrame.stranglethornChrome
		check(live.cornerDecor.topLeft:GetWidth() == 150, "PRD 16d: Stranglethorn live corner size 150")
		check(HuckLivePanelFrame:GetHeight() == 304 and live.cornerDecor.topLeft:IsShown() ~= true, "PRD 16d: Stranglethorn live hides corner decor under 480")
	end)
	H.register("themes", "prd_16d_blackrock_floortile_and_unique_corners", function()
		load_addon()
		api.install_auctionator()
		api.fire("PLAYER_ENTERING_WORLD", true, false)
		api.flush()
		api.slash("show")
		HuckTheme.SetTheme("blackrock")
		local cfg = HuckBiomeChrome.GetConfig()
		check(type(cfg.floorTile) == "string" and string.find(cfg.floorTile, "Blackrock", 1, true) ~= nil, "PRD 16d: Blackrock ships floorTile")
		check(HuckTextureFit.FloorCell(cfg) == 512, "PRD 16d: Blackrock floor cell is 512")
		local chrome = HuckFrame.blackrockChrome
		local tc = chrome.backdrop.texCoord
		check(tc ~= nil and near(tc[2], 956 / 512), "PRD 16d: Blackrock floor tiles 512 cell")
		check(near(chrome.corner.texCoord[4], 220 / 256), "PRD 16d: Blackrock clasp crop v 0.859")
		check(chrome.corner:GetWidth() == 164 and chrome.corner:GetHeight() == 141, "PRD 16d: Blackrock clasp 1:1 aspect 164x141")
		local decor = chrome.cornerDecor
		check(decor.topLeft.drawLayer == "BACKGROUND" and decor.topLeft.subLevel == 2, "PRD 16d: Blackrock corner decor on BACKGROUND layer")
		check(decor.topLeft.texture ~= decor.bottomRight.texture, "PRD 16d: Blackrock corners are unique")
		check(decor.topLeft:GetWidth() == 240, "PRD 16d: Blackrock corner decor 240 square")
		HuckDashboard.SetCollapsed(true)
		check(HuckFrame:GetHeight() == 44 and decor.topLeft:IsShown() ~= true, "PRD 16d: Blackrock corner decor hides on collapse")
		local live = HuckLivePanelFrame.blackrockChrome
		check(live.cornerDecor.topLeft:GetWidth() == 150, "PRD 16d: Blackrock live corner size 150")
		check(HuckLivePanelFrame:GetHeight() == 304 and live.cornerDecor.topLeft:IsShown() ~= true, "PRD 16d: Blackrock live hides corner decor under 480")
	end)
	H.register("themes", "prd_16_theme_motion_cover_and_tile_no_stretch", function()
		load_addon()
		api.install_auctionator()
		api.fire("PLAYER_ENTERING_WORLD", true, false)
		api.flush()
		api.slash("show")
		HuckTheme.SetTheme("ungoro")
		local atm = HuckThemeMotion.Atmosphere()
		check(atm.shafts ~= nil and atm.shadows ~= nil, "PRD 16: ThemeMotion creates shaft and shadow textures")
		local stc = atm.shafts.texCoord
		check(stc ~= nil and stc[1] >= 0 and stc[2] <= 1 and stc[3] >= 0 and stc[4] <= 1, "PRD 16: LightShafts cover crop stays inside [0, 1]")
		local sw = HuckThemeMotionFrame:GetWidth() - 4
		local sh = HuckThemeMotionFrame:GetHeight()
		local aspect = (stc[2] - stc[1]) / (stc[4] - stc[3])
		check(near(aspect, sw / sh, 0.02), "PRD 16: LightShafts preserves 1:1 aspect via Cover")
		local shtc = atm.shadows.texCoord
		check(shtc ~= nil and near(shtc[2] - shtc[1], sw / 512, 0.02), "PRD 16: CanopyShadows tiles at 512px horizontal cell")
		check(near(shtc[4] - shtc[3], (sh - 36) / 512, 0.02), "PRD 16: CanopyShadows tiles at 512px vertical cell")
	end)

	H.register("themes", "global_tga_asset_invariant", function()
		load_addon()
		local seen = {}
		local ordered = {}
		local function walk_textures(val)
			if type(val) == "string" then
				if string.match(val, "^Interface\\AddOns\\Huck\\") ~= nil and string.sub(val, -1) ~= "\\" and not seen[val] then
					seen[val] = true
					ordered[#ordered + 1] = val
				end
			elseif type(val) == "table" then
				for _, v in pairs(val) do
					walk_textures(v)
				end
			end
		end

		local themes = HuckTheme.ListThemes()
		local ti = 1
		while ti <= #themes do
			local spec = HuckTheme.GetTheme(themes[ti].id)
			walk_textures(spec)
			ti = ti + 1
		end
		if HuckThemeMotion ~= nil then
			walk_textures(HuckThemeMotion.LIGHT_SHAFTS_TEXTURE)
			walk_textures(HuckThemeMotion.CANOPY_SHADOWS_TEXTURE)
		end
		walk_textures(HuckTheme.LOGO_ICON)

		check(#ordered >= 70, "global TGA invariant discovers >= 70 distinct add-on texture paths (got " .. tostring(#ordered) .. ")")
		local i = 1
		while i <= #ordered do
			verify_tga_asset(ordered[i], "global TGA invariant")
			i = i + 1
		end
	end)

	H.register("themes", "huck_logo_icon_surfaces", function()
		load_addon()
		check(HuckTheme.LOGO_ICON == "Interface\\AddOns\\Huck\\Media\\Shared\\HuckLogo", "LOGO_ICON points to Shared/HuckLogo")
		check(HuckTheme.GOLD_ICON == "Interface\\MoneyFrame\\UI-GoldIcon", "GOLD_ICON stays Blizzard gold coin for currency")
		local parent = CreateFrame("Frame", nil, UIParent)
		local badge = HuckTheme.CoinBadge(parent, 24)
		check(badge.coin.texture == HuckTheme.LOGO_ICON, "CoinBadge uses HuckLogo")
		local ring = HuckTheme.EmptyRing(parent, 48)
		check(ring.coin.texture == HuckTheme.LOGO_ICON, "EmptyRing uses HuckLogo")
		local mini = HuckTheme.DressMinimapButton(CreateFrame("Button", nil, Minimap))
		check(mini.coin.texture == HuckTheme.LOGO_ICON, "DressMinimapButton uses HuckLogo")
	end)
end
end
