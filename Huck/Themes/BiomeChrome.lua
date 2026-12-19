local DEFAULT_SCRIM_TOP = { 18 / 255, 14 / 255, 9 / 255, 0.08 }
local DEFAULT_SCRIM_BOT = { 12 / 255, 10 / 255, 6 / 255, 0.16 }

local BiomeChrome = {}

local function SetShown(region, on)
	if region == nil then
		return
	end
	if on then
		if region.Show then
			region:Show()
		end
	elseif region.Hide then
		region:Hide()
	end
end

local function SetLayer(tex, layer, subLevel)
	if tex ~= nil and tex.SetDrawLayer then
		tex:SetDrawLayer(layer, subLevel)
	end
end

local function BuildBackdrop(frame, kind, cfg, inset)
	local backdrop = frame:CreateTexture(nil, "BACKGROUND")
	SetLayer(backdrop, "BACKGROUND", 1)
	backdrop:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -inset)
	backdrop:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, inset)
	local floorPath = (type(cfg.floorTile) == "string" and cfg.floorTile) or cfg.floor
	if backdrop.SetTexture and type(floorPath) == "string" then
		backdrop:SetTexture(floorPath)
	end
	if backdrop.SetVertexColor then
		backdrop:SetVertexColor(1, 1, 1, 1)
	end
	if backdrop.SetAlpha then
		local alpha = kind == "drawer" and (cfg.backdropAlphaDrawer or 0.92) or (cfg.backdropAlphaMain or 0.96)
		backdrop:SetAlpha(alpha)
	end
	return backdrop
end

local function BuildScrim(frame, cfg, inset)
	local Theme = HuckTheme
	local scrimTop = cfg.scrimTop or DEFAULT_SCRIM_TOP
	local scrimBot = cfg.scrimBot or DEFAULT_SCRIM_BOT
	local scrim = frame:CreateTexture(nil, "BACKGROUND")
	SetLayer(scrim, "BACKGROUND", 3)
	scrim:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -inset)
	scrim:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, inset)
	if Theme ~= nil and type(Theme.SetVerticalGradient) == "function" then
		Theme.SetVerticalGradient(scrim, scrimTop, scrimBot)
	elseif scrim.SetColorTexture then
		scrim:SetColorTexture(scrimTop[1], scrimTop[2], scrimTop[3], scrimTop[4] or 0.4)
	end
	return scrim
end

local function OverlayLevel(frame, kind)
	local base = (frame ~= nil and frame.GetFrameLevel and frame:GetFrameLevel()) or 0
	if kind == "main" then
		return base + 3
	end
	return base + 1
end

local function BuildOverlay(frame, kind)
	if type(CreateFrame) ~= "function" then
		return nil
	end
	local overlay = CreateFrame("Frame", nil, frame)
	overlay:SetAllPoints(frame)
	if overlay.EnableMouse then
		overlay:EnableMouse(false)
	end
	if overlay.SetFrameLevel and frame.GetFrameLevel then
		overlay:SetFrameLevel(OverlayLevel(frame, kind))
	end
	return overlay
end

local function BuildBezel(decorHost, kind, spec, cfg, inset)
	local hasPaintedRails = type(cfg.railH) == "string"
		or type(cfg.railBot) == "string"
		or type(cfg.railV) == "string"
		or type(cfg.railR) == "string"
	local railColor = cfg.railColor or (spec.tokens and spec.tokens.CHROME_FRAME) or { 0.36, 0.24, 0.13, 1 }
	local function MakeRail(pA, rA, oxA, oyA, pB, rB, oxB, oyB, w, h, texPath)
		local tex = decorHost:CreateTexture(nil, "BORDER")
		SetLayer(tex, "BORDER", 2)
		tex:SetPoint(pA, decorHost, rA, oxA, oyA)
		tex:SetPoint(pB, decorHost, rB, oxB, oyB)
		if w then
			tex:SetWidth(w)
		end
		if h then
			tex:SetHeight(h)
		end
		if type(texPath) == "string" and tex.SetTexture then
			tex:SetTexture(texPath)
			if tex.SetVertexColor then
				tex:SetVertexColor(1, 1, 1, 1)
			end
		elseif tex.SetColorTexture then
			tex:SetColorTexture(railColor[1], railColor[2], railColor[3], railColor[4] or 1)
		end
		return tex
	end
	if hasPaintedRails then
		local t, out
		if kind == "main" then
			t = cfg.railThicknessMain or 14
			out = cfg.railOutsetMain or 5
		elseif kind == "drawer" then
			t = cfg.railThicknessDrawer or 11
			out = cfg.railOutsetDrawer or 4
		else
			t = cfg.railThicknessLive or 9
			out = cfg.railOutsetLive or 3
		end
		return {
			top = MakeRail("TOPLEFT", "TOPLEFT", -out, out, "TOPRIGHT", "TOPRIGHT", out, out, nil, t, cfg.railH),
			bottom = MakeRail("BOTTOMLEFT", "BOTTOMLEFT", -out, -out, "BOTTOMRIGHT", "BOTTOMRIGHT", out, -out, nil, t, cfg.railBot or cfg.railH),
			left = MakeRail("TOPLEFT", "TOPLEFT", -out, out, "BOTTOMLEFT", "BOTTOMLEFT", -out, -out, t, nil, cfg.railV),
			right = MakeRail("TOPRIGHT", "TOPRIGHT", out, out, "BOTTOMRIGHT", "BOTTOMRIGHT", out, -out, t, nil, cfg.railR or cfg.railV),
		}
	end
	local t = kind == "live" and 3 or 4
	return {
		top = MakeRail("TOPLEFT", "TOPLEFT", inset, -inset, "TOPRIGHT", "TOPRIGHT", -inset, -inset, nil, t),
		bottom = MakeRail("BOTTOMLEFT", "BOTTOMLEFT", inset, inset, "BOTTOMRIGHT", "BOTTOMRIGHT", -inset, inset, nil, t),
		left = MakeRail("TOPLEFT", "TOPLEFT", inset, -inset, "BOTTOMLEFT", "BOTTOMLEFT", inset, inset, t, nil),
		right = MakeRail("TOPRIGHT", "TOPRIGHT", -inset, -inset, "BOTTOMRIGHT", "BOTTOMRIGHT", -inset, inset, t, nil),
	}
end

local function ResolveMedallionOffset(offsetCfg, cornerKey, signX, signY, defaultOff)
	if type(offsetCfg) == "table" then
		local perCorner = offsetCfg[cornerKey]
		if type(perCorner) == "table" and type(perCorner[1]) == "number" then
			return perCorner[1], type(perCorner[2]) == "number" and perCorner[2] or 0
		end
		if type(offsetCfg[1]) == "number" then
			return signX * offsetCfg[1], signY * (type(offsetCfg[2]) == "number" and offsetCfg[2] or offsetCfg[1])
		end
	end
	return signX * defaultOff, signY * defaultOff
end

local function BuildCornerAccents(decorHost, kind, spec, cfg, hasCorner)
	if type(cfg.medallion) == "string" then
		local medSize, defaultOff, offsetCfg
		if kind == "main" then
			medSize = cfg.medallionSizeMain or 34
			defaultOff = 2
			offsetCfg = cfg.medallionOffsetMain
		elseif kind == "drawer" then
			medSize = cfg.medallionSizeDrawer or 28
			defaultOff = 2
			offsetCfg = cfg.medallionOffsetDrawer
		else
			medSize = cfg.medallionSizeLive or 20
			defaultOff = 1.5
			offsetCfg = cfg.medallionOffsetLive
		end
		local function MakeMedallion(cornerKey, cornerPoint, signX, signY)
			local ox, oy = ResolveMedallionOffset(offsetCfg, cornerKey, signX, signY, defaultOff)
			local tex = decorHost:CreateTexture(nil, "OVERLAY")
			SetLayer(tex, "OVERLAY", 2)
			tex:SetSize(medSize, medSize)
			tex:SetPoint("CENTER", decorHost, cornerPoint, ox, oy)
			if tex.SetTexture then
				tex:SetTexture(cfg.medallion)
			end
			if tex.SetVertexColor then
				tex:SetVertexColor(1, 1, 1, 1)
			end
			return tex
		end
		local medallions = {
			topLeft = MakeMedallion("topLeft", "TOPLEFT", 1, -1),
			bottomLeft = MakeMedallion("bottomLeft", "BOTTOMLEFT", 1, 1),
			bottomRight = MakeMedallion("bottomRight", "BOTTOMRIGHT", -1, 1),
		}
		if not hasCorner then
			medallions.topRight = MakeMedallion("topRight", "TOPRIGHT", -1, -1)
		end
		return nil, medallions
	end
	local Theme = HuckTheme
	local studSize = kind == "live" and 4 or 6
	local studInset = kind == "live" and 3 or 4
	local studColor = cfg.studColor or (spec.tokens and spec.tokens.ACCENT) or { 0.9, 0.74, 0.35 }
	local function MakeStud(point, ox, oy)
		local tex = decorHost:CreateTexture(nil, "OVERLAY")
		SetLayer(tex, "OVERLAY", 2)
		tex:SetSize(studSize, studSize)
		tex:SetPoint(point, decorHost, point, ox, oy)
		if tex.SetColorTexture then
			tex:SetColorTexture(studColor[1], studColor[2], studColor[3], 1)
		end
		if Theme ~= nil and type(Theme.Mask) == "function" then
			Theme.Mask(tex, Theme.CIRCLE_MASK)
		end
		return tex
	end
	return {
		topLeft = MakeStud("TOPLEFT", studInset, -studInset),
		topRight = MakeStud("TOPRIGHT", -studInset, -studInset),
		bottomLeft = MakeStud("BOTTOMLEFT", studInset, studInset),
		bottomRight = MakeStud("BOTTOMRIGHT", -studInset, studInset),
	}, nil
end

local function BuildCornerOrnament(decorHost, kind, spec, cfg, hasCorner)
	if not hasCorner then
		return nil
	end
	local corner = decorHost:CreateTexture(nil, "OVERLAY")
	SetLayer(corner, "OVERLAY", 4)
	local sz = kind == "live" and (cfg.cornerSizeLive or { 72, 36 }) or (cfg.cornerSizeMain or { 96, 48 })
	local overhang = kind == "live" and (cfg.cornerOverhangLive or { 2, 2 }) or (cfg.cornerOverhangMain or { 2, 2 })
	corner:SetSize(sz[1], sz[2])
	corner:SetPoint("TOPRIGHT", decorHost, "TOPRIGHT", overhang[1] or 2, overhang[2] or 2)
	if corner.SetTexture then
		corner:SetTexture(cfg.corner)
	end
	if corner.SetTexCoord and HuckTextureFit ~= nil then
		local dims = HuckTextureFit.Dims(cfg, spec and spec.id)
		local use = dims.cornerUse
		corner:SetTexCoord(HuckTextureFit.Rect(use[1], use[2], use[3], use[4], use[5], use[6]))
	end
	if corner.SetVertexColor then
		corner:SetVertexColor(1, 1, 1, 1)
	end
	return corner
end

local function BuildCornerDecor(frame, kind, cfg, inset)
	local paths = type(cfg) == "table" and cfg.cornerDecor or nil
	if type(paths) ~= "table" or kind == "drawer" then
		return nil
	end
	local size = kind == "live" and (cfg.cornerDecorSizeLive or 150) or (cfg.cornerDecorSizeMain or 240)
	local alpha = cfg.backdropAlphaMain or 0.96
	local topOff = inset
	local botOff = inset
	if kind == "main" then
		local titleH = (HuckTheme ~= nil and type(HuckTheme.TITLE_H) == "number" and HuckTheme.TITLE_H) or 44
		local tabH = (HuckTheme ~= nil and type(HuckTheme.TAB_H) == "number" and HuckTheme.TAB_H) or 36
		local footH = (HuckTheme ~= nil and type(HuckTheme.CONTENT_BOTTOM) == "number" and HuckTheme.CONTENT_BOTTOM) or 30
		topOff = titleH + tabH
		botOff = footH
	end
	local function Make(key, point, ox, oy)
		local path = paths[key]
		if type(path) ~= "string" then
			return nil
		end
		local tex = frame:CreateTexture(nil, "BACKGROUND")
		SetLayer(tex, "BACKGROUND", 2)
		tex:SetSize(size, size)
		tex:SetPoint(point, frame, point, ox, oy)
		if tex.SetTexture then
			tex:SetTexture(path)
		end
		if tex.SetVertexColor then
			tex:SetVertexColor(1, 1, 1, 1)
		end
		if tex.SetAlpha then
			tex:SetAlpha(alpha)
		end
		return tex
	end
	return {
		topLeft = Make("topLeft", "TOPLEFT", inset, -topOff),
		topRight = Make("topRight", "TOPRIGHT", -inset, -topOff),
		bottomLeft = Make("bottomLeft", "BOTTOMLEFT", inset, botOff),
		bottomRight = Make("bottomRight", "BOTTOMRIGHT", -inset, botOff),
	}
end

local function TileRail(tex, path, canTile, Fit, l, r, t, b)
	if tex == nil or tex.SetTexCoord == nil or type(path) ~= "string" then
		return
	end
	Fit.ApplyWrap(tex, path)
	if canTile then
		tex:SetTexCoord(l, r, t, b)
	end
end

local function LayoutMaterialBar(tex, w, t)
	if tex == nil or tex.SetTexCoord == nil or HuckTextureFit == nil then
		return
	end
	if type(w) ~= "number" or w < 1 then
		w = 956
	end
	if type(t) ~= "number" or t < 1 then
		t = 32
	end
	local caps = HuckTextureFit.Caps()
	if caps.wrap == true or caps.horizTile == true then
		tex:SetTexCoord(HuckTextureFit.StripX(w, t, 512, 32))
	end
end

local function RailThickness(kind, cfg)
	if kind == "main" then
		return cfg.railThicknessMain or 14, cfg.railOutsetMain or 5
	end
	if kind == "drawer" then
		return cfg.railThicknessDrawer or 11, cfg.railOutsetDrawer or 4
	end
	return cfg.railThicknessLive or 9, cfg.railOutsetLive or 3
end

local function LayoutChrome(frame, chrome, kind, spec, cfg)
	if type(chrome) ~= "table" or type(cfg) ~= "table" or HuckTextureFit == nil then
		return
	end
	local w = (frame.GetWidth and frame:GetWidth()) or 0
	local h = (frame.GetHeight and frame:GetHeight()) or 0
	if w <= 0 or h <= 0 then
		return
	end
	local Fit = HuckTextureFit
	local caps = Fit.Caps()
	local dims = Fit.Dims(cfg, spec and spec.id)
	local fw = w - 4
	local fh = h - 4
	if fw < 1 then fw = 1 end
	if fh < 1 then fh = 1 end
	if chrome.backdrop ~= nil and chrome.backdrop.SetTexCoord then
		local floorPath, isTile = Fit.FloorPath(cfg)
		if type(floorPath) == "string" then
			if isTile then
				Fit.ApplyWrap(chrome.backdrop, floorPath)
			elseif chrome.backdrop.SetTexture then
				chrome.backdrop:SetTexture(floorPath)
			end
		end
		chrome.backdrop:SetTexCoord(Fit.FloorCoords(fw, fh, cfg, caps))
	end
	local thick, out = RailThickness(kind, cfg)
	local bezel = chrome.bezel
	local canTile = caps.wrap == true or caps.horizTile == true or caps.vertTile == true
	if type(bezel) == "table" then
		local railW, railH = w + out * 2, h + out * 2
		local sx = { Fit.StripX(railW, thick, dims.railH[1], dims.railH[2]) }
		local sxb = { Fit.StripX(railW, thick, dims.railBot[1], dims.railBot[2]) }
		local sy = { Fit.StripY(railH, thick, dims.railV[1], dims.railV[2]) }
		local syr = { Fit.StripY(railH, thick, dims.railR[1], dims.railR[2]) }
		TileRail(bezel.top, cfg.railH, canTile, Fit, sx[1], sx[2], sx[3], sx[4])
		TileRail(bezel.bottom, cfg.railBot or cfg.railH, canTile, Fit, sxb[1], sxb[2], sxb[3], sxb[4])
		TileRail(bezel.left, cfg.railV, canTile, Fit, sy[1], sy[2], sy[3], sy[4])
		TileRail(bezel.right, cfg.railR or cfg.railV, canTile, Fit, syr[1], syr[2], syr[3], syr[4])
	end
	if chrome.corner ~= nil and chrome.corner.SetTexCoord then
		local use = dims.cornerUse
		chrome.corner:SetTexCoord(Fit.Rect(use[1], use[2], use[3], use[4], use[5], use[6]))
	end
	if kind == "main" and frame.tabBannerTex ~= nil and frame.tabBannerTex.SetTexCoord and type(cfg.banner) == "string" then
		local bar = frame.tabBar
		local bw = (bar ~= nil and bar.GetWidth and bar:GetWidth()) or fw
		local bh = (bar ~= nil and bar.GetHeight and bar:GetHeight()) or 36
		if bw < 1 then bw = fw end
		if bh < 1 then bh = 36 end
		frame.tabBannerTex:SetTexCoord(Fit.Cover(dims.banner[1], dims.banner[2], bw, bh, 0.5, cfg.bannerFocus or 0.40))
	end
	if kind == "main" then
		local titleH = (frame.titleBar ~= nil and frame.titleBar.GetHeight and frame.titleBar:GetHeight()) or 42
		LayoutMaterialBar(frame.titleMatTex, fw, titleH)
		local footerH = (frame.footer ~= nil and frame.footer.GetHeight and frame.footer:GetHeight()) or 28
		LayoutMaterialBar(frame.footerMatTex, fw, footerH)
		local tall = h >= 480
		SetShown(chrome.corner, tall)
		if type(chrome.medallions) == "table" then
			SetShown(chrome.medallions.topLeft, tall)
			SetShown(chrome.medallions.topRight, tall)
			SetShown(chrome.medallions.bottomLeft, tall)
			SetShown(chrome.medallions.bottomRight, tall)
		end
	end
	if type(chrome.cornerDecor) == "table" then
		local showDecor = h >= 480
		SetShown(chrome.cornerDecor.topLeft, showDecor)
		SetShown(chrome.cornerDecor.topRight, showDecor)
		SetShown(chrome.cornerDecor.bottomLeft, showDecor)
		SetShown(chrome.cornerDecor.bottomRight, showDecor)
	end
end

local function HookSizeChanged(frame, kind)
	if type(frame) ~= "table" or frame.huckSizeHooked == true or type(frame.HookScript) ~= "function" then
		return
	end
	frame.huckSizeHooked = true
	frame:HookScript("OnSizeChanged", function(self)
		if HuckBiomeChrome ~= nil then
			HuckBiomeChrome.Relayout(self, kind)
		end
	end)
end

local function EnsureChrome(frame, kind, spec, cfg)
	if type(frame) ~= "table" or type(frame.CreateTexture) ~= "function" then
		return nil
	end
	local chromeKey = cfg.chromeKey or (tostring(spec.id or "biome") .. "Chrome")
	local chrome = frame[chromeKey]
	if type(chrome) == "table" then
		return chrome
	end
	local inset = 2
	local backdrop = BuildBackdrop(frame, kind, cfg, inset)
	local cornerDecor = BuildCornerDecor(frame, kind, cfg, inset)
	local scrim = BuildScrim(frame, cfg, inset)
	local overlay = BuildOverlay(frame, kind)
	local decorHost = overlay or frame
	local hasCorner = (kind == "main" or kind == "live") and type(cfg.corner) == "string"
	local bezel = BuildBezel(decorHost, kind, spec, cfg, inset)
	local studs, medallions = BuildCornerAccents(decorHost, kind, spec, cfg, hasCorner)
	local corner = BuildCornerOrnament(decorHost, kind, spec, cfg, hasCorner)
	HookSizeChanged(frame, kind)

	chrome = {
		id = spec.id,
		kind = kind,
		backdrop = backdrop,
		scrim = scrim,
		overlay = overlay,
		bezel = bezel,
		studs = studs,
		medallions = medallions,
		corner = corner,
		vine = corner,
		cornerDecor = cornerDecor,
	}
	frame[chromeKey] = chrome
	return chrome
end

function BiomeChrome.Apply(frame, kind, spec, cfg)
	local chrome = EnsureChrome(frame, kind, spec, cfg)
	if chrome == nil then
		return nil
	end
	SetShown(chrome.backdrop, true)
	SetShown(chrome.scrim, true)
	if chrome.overlay ~= nil then
		if chrome.overlay.SetFrameLevel and frame.GetFrameLevel then
			chrome.overlay:SetFrameLevel(OverlayLevel(frame, kind))
		end
		SetShown(chrome.overlay, true)
	end
	if type(chrome.bezel) == "table" then
		SetShown(chrome.bezel.top, true)
		SetShown(chrome.bezel.bottom, true)
		SetShown(chrome.bezel.left, true)
		SetShown(chrome.bezel.right, true)
	end
	if type(chrome.studs) == "table" then
		SetShown(chrome.studs.topLeft, true)
		SetShown(chrome.studs.topRight, true)
		SetShown(chrome.studs.bottomLeft, true)
		SetShown(chrome.studs.bottomRight, true)
	end
	if type(chrome.medallions) == "table" then
		SetShown(chrome.medallions.topLeft, true)
		SetShown(chrome.medallions.topRight, true)
		SetShown(chrome.medallions.bottomLeft, true)
		SetShown(chrome.medallions.bottomRight, true)
	end
	if chrome.corner ~= nil then
		local collapsedMain = kind == "main"
			and HuckDashboard ~= nil
			and type(HuckDashboard.IsCollapsed) == "function"
			and HuckDashboard.IsCollapsed() == true
		SetShown(chrome.corner, not collapsedMain)
	end
	if type(chrome.cornerDecor) == "table" then
		SetShown(chrome.cornerDecor.topLeft, true)
		SetShown(chrome.cornerDecor.topRight, true)
		SetShown(chrome.cornerDecor.bottomLeft, true)
		SetShown(chrome.cornerDecor.bottomRight, true)
	end
	LayoutChrome(frame, chrome, kind, spec, cfg)
	return chrome
end

function BiomeChrome.Relayout(frame, kind)
	local cfg = type(frame) == "table" and BiomeChrome.GetConfig() or nil
	if type(cfg) ~= "table" then
		return
	end
	local spec = HuckTheme ~= nil and type(HuckTheme.GetTheme) == "function" and HuckTheme.GetTheme() or nil
	local chromeKey = cfg.chromeKey or (tostring((spec and spec.id) or "biome") .. "Chrome")
	LayoutChrome(frame, frame[chromeKey], kind or "main", spec, cfg)
end

function BiomeChrome.Clear(frame, spec, cfg)
	if type(frame) ~= "table" then
		return
	end
	local chromeKey = cfg.chromeKey or (tostring(spec.id or "biome") .. "Chrome")
	local chrome = frame[chromeKey]
	if type(chrome) ~= "table" then
		return
	end
	SetShown(chrome.backdrop, false)
	SetShown(chrome.scrim, false)
	SetShown(chrome.overlay, false)
	if type(chrome.bezel) == "table" then
		SetShown(chrome.bezel.top, false)
		SetShown(chrome.bezel.bottom, false)
		SetShown(chrome.bezel.left, false)
		SetShown(chrome.bezel.right, false)
	end
	if type(chrome.studs) == "table" then
		SetShown(chrome.studs.topLeft, false)
		SetShown(chrome.studs.topRight, false)
		SetShown(chrome.studs.bottomLeft, false)
		SetShown(chrome.studs.bottomRight, false)
	end
	if type(chrome.medallions) == "table" then
		SetShown(chrome.medallions.topLeft, false)
		SetShown(chrome.medallions.topRight, false)
		SetShown(chrome.medallions.bottomLeft, false)
		SetShown(chrome.medallions.bottomRight, false)
	end
	SetShown(chrome.corner, false)
	if type(chrome.cornerDecor) == "table" then
		SetShown(chrome.cornerDecor.topLeft, false)
		SetShown(chrome.cornerDecor.topRight, false)
		SetShown(chrome.cornerDecor.bottomLeft, false)
		SetShown(chrome.cornerDecor.bottomRight, false)
	end
end

function BiomeChrome.PaintRowCue(cue, active, texturePath, size)
	if cue == nil then
		return
	end
	local dim = type(size) == "number" and size or 14
	if cue.SetSize then
		cue:SetSize(dim, dim)
	end
	local parent = cue.GetParent and cue:GetParent() or nil
	if parent ~= nil and cue.ClearAllPoints and cue.SetPoint then
		cue:ClearAllPoints()
		cue:SetPoint("LEFT", parent, "LEFT", 1, 0)
	end
	if cue.SetTexture and type(texturePath) == "string" then
		cue:SetTexture(texturePath)
	end
	if cue.SetVertexColor then
		cue:SetVertexColor(1, 1, 1, 1)
	end
	SetShown(cue, active == true)
end

function BiomeChrome.GetConfig(themeId)
	if HuckTheme == nil or type(HuckTheme.GetTheme) ~= "function" then
		return nil
	end
	local spec = HuckTheme.GetTheme(themeId)
	if type(spec) == "table" and type(spec.chrome) == "table" then
		return spec.chrome
	end
	return nil
end

function BiomeChrome.ApplyMaterialBar(matTex, fillTex, texPath, topRgb, botRgb)
	local Theme = HuckTheme
	if type(texPath) == "string" and matTex ~= nil then
		if HuckTextureFit ~= nil and type(HuckTextureFit.ApplyWrap) == "function" then
			HuckTextureFit.ApplyWrap(matTex, texPath)
		elseif matTex.SetTexture then
			matTex:SetTexture(texPath)
		end
		local parent = matTex.GetParent and matTex:GetParent()
		local w = (parent ~= nil and parent.GetWidth and parent:GetWidth()) or 0
		local t = (parent ~= nil and parent.GetHeight and parent:GetHeight()) or 0
		LayoutMaterialBar(matTex, w, t)
		if matTex.SetVertexColor then
			matTex:SetVertexColor(1, 1, 1, 1)
		end
		if matTex.SetAlpha then
			matTex:SetAlpha(1)
		end
		SetShown(matTex, true)
		if fillTex ~= nil and Theme ~= nil and type(Theme.SetVerticalGradient) == "function" and type(topRgb) == "table" then
			local topSheen = { topRgb[1], topRgb[2], topRgb[3], 0.58 }
			local botSrc = type(botRgb) == "table" and botRgb or topRgb
			local botSheen = { botSrc[1], botSrc[2], botSrc[3], 0.72 }
			Theme.SetVerticalGradient(fillTex, topSheen, botSheen)
		end
		return true
	end
	SetShown(matTex, false)
	if fillTex ~= nil and Theme ~= nil and type(Theme.SetVerticalGradient) == "function" then
		Theme.SetVerticalGradient(fillTex, topRgb, botRgb)
	end
	return false
end

function BiomeChrome.ApplyBannerBar(bannerTex, fillTex, bannerPath, windowRgb, topRgb, botRgb)
	local Theme = HuckTheme
	if type(bannerPath) == "string" and bannerTex ~= nil then
		if bannerTex.SetTexture then
			bannerTex:SetTexture(bannerPath)
		end
		if bannerTex.SetTexCoord and HuckTextureFit ~= nil then
			local parent = bannerTex.GetParent and bannerTex:GetParent()
			local w = (parent ~= nil and parent.GetWidth and parent:GetWidth()) or 956
			local h = (parent ~= nil and parent.GetHeight and parent:GetHeight()) or 36
			if w < 1 then w = 956 end
			if h < 1 then h = 36 end
			local chromeCfg = BiomeChrome.GetConfig()
			local focus = (type(chromeCfg) == "table" and chromeCfg.bannerFocus) or 0.40
			bannerTex:SetTexCoord(HuckTextureFit.Cover(1024, 256, w, h, 0.5, focus))
		end
		if bannerTex.SetVertexColor then
			bannerTex:SetVertexColor(1, 1, 1, 1)
		end
		if bannerTex.SetAlpha then
			bannerTex:SetAlpha(1)
		end
		SetShown(bannerTex, true)
		if fillTex ~= nil and Theme ~= nil and type(Theme.SetVerticalGradient) == "function" and type(windowRgb) == "table" then
			local topEdge = { windowRgb[1], windowRgb[2], windowRgb[3], 0.24 }
			local botEdge = { windowRgb[1], windowRgb[2], windowRgb[3], 0.36 }
			Theme.SetVerticalGradient(fillTex, topEdge, botEdge)
		end
		return true
	end
	SetShown(bannerTex, false)
	if fillTex ~= nil and Theme ~= nil and type(Theme.SetVerticalGradient) == "function" then
		Theme.SetVerticalGradient(fillTex, topRgb, botRgb)
	end
	return false
end

function BiomeChrome.Attach(spec, cfg)
	if type(spec) ~= "table" or type(cfg) ~= "table" then
		return spec
	end
	spec.chrome = cfg
	spec.chromeKey = cfg.chromeKey or (tostring(spec.id or "biome") .. "Chrome")
	function spec.ApplyBackdrop(frame, kind)
		return BiomeChrome.Apply(frame, kind, spec, cfg)
	end
	function spec.ClearBackdrop(frame)
		BiomeChrome.Clear(frame, spec, cfg)
	end
	if type(cfg.rowCue) == "string" then
		function spec.PaintRowCue(cue, active)
			BiomeChrome.PaintRowCue(cue, active, cfg.rowCue, cfg.rowCueSize)
		end
	end
	return spec
end

HuckBiomeChrome = BiomeChrome
