local POOL_SIZE = 10
local MAX_ELAPSED = 0.1
local FALLBACK_W = 946
local FALLBACK_H = 546
local SHARED_MEDIA = "Interface\\AddOns\\Huck\\Media\\Shared\\"
local LIGHT_SHAFTS_TEXTURE = SHARED_MEDIA .. "LightShafts"
local CANOPY_SHADOWS_TEXTURE = SHARED_MEDIA .. "CanopyShadows"

local DEFAULT_LIGHT = {
	shaftColor = { 1, 0.88, 0.55 },
	shaftAlpha = 0.28,
	shadowColor = { 0.08, 0.11, 0.06 },
	shadowAlpha = 0.26,
	driftSpeed = 0.032,
}

local DEFAULT_SEEDS = {
	{
		xFrac = 0.08, yFrac = 0.22, size = 26, speed = 18, swayAmp = 18,
		swayFreq = 0.85, rotSpeed = 0.55, flipSpeed = 1.35, maxAlpha = 0.88, phase = 0.2, rot = 0.4, flip = 0.1,
	},
	{
		xFrac = 0.24, yFrac = 0.02, size = 22, speed = 19, swayAmp = 14,
		swayFreq = 1.05, rotSpeed = -0.62, flipSpeed = 1.60, maxAlpha = 0.84, phase = 1.4, rot = 1.1, flip = 0.9,
	},
	{
		xFrac = 0.36, yFrac = 0.54, size = 24, speed = 16, swayAmp = 20,
		swayFreq = 0.78, rotSpeed = 0.48, flipSpeed = 1.20, maxAlpha = 0.86, phase = 2.1, rot = 1.8, flip = 1.5,
	},
	{
		xFrac = 0.48, yFrac = 0.34, size = 28, speed = 15, swayAmp = 22,
		swayFreq = 0.72, rotSpeed = 0.44, flipSpeed = 1.15, maxAlpha = 0.90, phase = 2.6, rot = 2.0, flip = 1.7,
	},
	{
		xFrac = 0.60, yFrac = 0.035, size = 24, speed = 20, swayAmp = 15,
		swayFreq = 0.96, rotSpeed = -0.54, flipSpeed = 1.50, maxAlpha = 0.86, phase = 3.2, rot = 0.6, flip = 2.2,
	},
	{
		xFrac = 0.66, yFrac = 0.74, size = 30, speed = 19, swayAmp = 16,
		swayFreq = 0.95, rotSpeed = -0.50, flipSpeed = 1.45, maxAlpha = 0.92, phase = 3.7, rot = 0.8, flip = 2.5,
	},
	{
		xFrac = 0.76, yFrac = 0.44, size = 20, speed = 23, swayAmp = 13,
		swayFreq = 1.18, rotSpeed = 0.70, flipSpeed = 1.75, maxAlpha = 0.80, phase = 4.4, rot = 2.6, flip = 0.5,
	},
	{
		xFrac = 0.84, yFrac = 0.05, size = 22, speed = 21, swayAmp = 12,
		swayFreq = 1.10, rotSpeed = 0.60, flipSpeed = 1.55, maxAlpha = 0.82, phase = 4.9, rot = 2.8, flip = 0.4,
	},
	{
		xFrac = 0.90, yFrac = 0.64, size = 26, speed = 17, swayAmp = 15,
		swayFreq = 0.82, rotSpeed = -0.58, flipSpeed = 1.30, maxAlpha = 0.88, phase = 5.4, rot = 1.4, flip = 1.1,
	},
	{
		xFrac = 0.52, yFrac = 0.88, size = 24, speed = 16, swayAmp = 17,
		swayFreq = 0.88, rotSpeed = 0.52, flipSpeed = 1.25, maxAlpha = 0.84, phase = 5.9, rot = 1.9, flip = 2.1,
	},
}

local Motion = {
	POOL_SIZE = POOL_SIZE,
	MAX_ELAPSED = MAX_ELAPSED,
	LIGHT_SHAFTS_TEXTURE = LIGHT_SHAFTS_TEXTURE,
	CANOPY_SHADOWS_TEXTURE = CANOPY_SHADOWS_TEXTURE,
	TEXTURES = {},
}

local S = {
	host = nil,
	driver = nil,
	eventFrame = nil,
	shaftTex = nil,
	shadowTex = nil,
	lightSpec = DEFAULT_LIGHT,
	lightPhase = 0,
	shadowU = 0,
	shadowV = 0,
	particles = {},
	boundThemeId = nil,
	mode = "fall",
	tumble = true,
	pulseAlpha = false,
	running = false,
	collapsed = false,
	inCombat = false,
	themeBound = false,
	tickCount = 0,
	lastDt = 0,
}

local function InCombatNow()
	if S.inCombat == true then
		return true
	end
	if type(InCombatLockdown) == "function" then
		local ok, locked = pcall(InCombatLockdown)
		if ok and locked == true then
			return true
		end
	end
	return false
end

local function HostDimensions()
	local w = FALLBACK_W
	local h = FALLBACK_H
	if S.driver ~= nil then
		local dw = S.driver.GetWidth and S.driver:GetWidth()
		local dh = S.driver.GetHeight and S.driver:GetHeight()
		if type(dw) == "number" and dw > 20 then
			w = dw
		end
		if type(dh) == "number" and dh > 20 then
			h = dh
		end
	end
	return w, h
end

local function ActiveThemeMotion()
	if HuckTheme == nil or type(HuckTheme.GetTheme) ~= "function" then
		return nil, nil
	end
	local spec = HuckTheme.GetTheme()
	if type(spec) ~= "table" or type(spec.motion) ~= "table" then
		return nil, nil
	end
	local textures = spec.motion.textures
	if type(textures) ~= "table" or #textures == 0 then
		return nil, nil
	end
	return spec.id, spec.motion
end

local function HideAtmosphere()
	if S.shaftTex ~= nil and S.shaftTex.Hide then
		S.shaftTex:Hide()
	end
	if S.shadowTex ~= nil and S.shadowTex.Hide then
		S.shadowTex:Hide()
	end
end

local function PaintAtmosphere()
	local light = type(S.lightSpec) == "table" and S.lightSpec or DEFAULT_LIGHT
	local w, h = HostDimensions()
	local tabH = HuckTheme and HuckTheme.TAB_H or 36
	if S.shaftTex ~= nil then
		local sc = type(light.shaftColor) == "table" and light.shaftColor or DEFAULT_LIGHT.shaftColor
		local baseA = type(light.shaftAlpha) == "number" and light.shaftAlpha or DEFAULT_LIGHT.shaftAlpha
		local sw = math.max(1, w - 4)
		local sh = math.max(1, h)
		local cl, cr, ct, cb = 0, 1, 0, 1
		if HuckTextureFit ~= nil and type(HuckTextureFit.Cover) == "function" then
			cl, cr, ct, cb = HuckTextureFit.Cover(512, 512, sw, sh, 0.5, 0.5)
		end
		local spanU = (cr - cl) * 0.92
		local spanV = (cb - ct) * 0.92
		local midU = (cl + cr) * 0.5
		local midV = (ct + cb) * 0.5
		local maxDriftU = math.min(0.04, midU - spanU * 0.5, 1 - (midU + spanU * 0.5))
		local maxDriftV = math.min(0.02, midV - spanV * 0.5, 1 - (midV + spanV * 0.5))
		if maxDriftU < 0 then maxDriftU = 0 end
		if maxDriftV < 0 then maxDriftV = 0 end
		local drift = maxDriftU * math.sin(S.lightPhase)
		local vDrift = maxDriftV * math.cos(S.lightPhase * 0.7)
		local u0 = midU - spanU * 0.5 + drift
		local u1 = midU + spanU * 0.5 + drift
		local v0 = midV - spanV * 0.5 + vDrift
		local v1 = midV + spanV * 0.5 + vDrift
		if S.shaftTex.SetTexCoord then
			S.shaftTex:SetTexCoord(u0, u1, v0, v1)
		end
		if S.shaftTex.SetVertexColor then
			S.shaftTex:SetVertexColor(sc[1] or 1, sc[2] or 1, sc[3] or 1, 1)
		end
		if S.shaftTex.SetAlpha then
			S.shaftTex:SetAlpha(baseA * (0.72 + 0.28 * math.sin(S.lightPhase * 1.15)))
		end
		if S.shaftTex.Show then
			S.shaftTex:Show()
		end
	end
	if S.shadowTex ~= nil then
		local shc = type(light.shadowColor) == "table" and light.shadowColor or DEFAULT_LIGHT.shadowColor
		local shA = type(light.shadowAlpha) == "number" and light.shadowAlpha or DEFAULT_LIGHT.shadowAlpha
		local u = S.shadowU
		local v = S.shadowV
		local shadowW = math.max(1, w - 4)
		local shadowH = math.max(1, h - tabH)
		if S.shadowTex.SetTexCoord then
			S.shadowTex:SetTexCoord(u, u + shadowW / 512, v, v + shadowH / 512)
		end
		if S.shadowTex.SetVertexColor then
			S.shadowTex:SetVertexColor(shc[1] or 0.1, shc[2] or 0.1, shc[3] or 0.1, 1)
		end
		if S.shadowTex.SetAlpha then
			S.shadowTex:SetAlpha(shA)
		end
		if S.shadowTex.Show then
			S.shadowTex:Show()
		end
	end
end

local function HideAllParticles()
	local i = 1
	while i <= #S.particles do
		local p = S.particles[i]
		if p ~= nil and p.tex ~= nil and p.tex.Hide then
			p.tex:Hide()
		end
		i = i + 1
	end
end

local function ApplyThemeMotionSpec(themeId, mspec)
	if type(mspec) ~= "table" or type(mspec.textures) ~= "table" or #mspec.textures == 0 then
		return false
	end
	if S.boundThemeId == themeId and #S.particles == POOL_SIZE then
		return true
	end
	S.boundThemeId = themeId
	S.mode = mspec.mode or "fall"
	S.tumble = mspec.tumble ~= false
	S.pulseAlpha = mspec.pulseAlpha == true
	S.lightSpec = type(mspec.light) == "table" and mspec.light or DEFAULT_LIGHT
	Motion.TEXTURES = mspec.textures

	local seeds = type(mspec.seeds) == "table" and #mspec.seeds >= POOL_SIZE and mspec.seeds or DEFAULT_SEEDS
	local speedScale = type(mspec.speedScale) == "number" and mspec.speedScale or 1
	local sizeScale = type(mspec.sizeScale) == "number" and mspec.sizeScale or 1
	local alphaScale = type(mspec.alphaScale) == "number" and mspec.alphaScale or 1
	local w, h = HostDimensions()

	local i = 1
	while i <= #S.particles do
		local p = S.particles[i]
		local seed = seeds[i] or DEFAULT_SEEDS[i]
		local path = mspec.textures[((i - 1) % #mspec.textures) + 1]
		p.path = path
		p.xFrac = seed.xFrac
		p.size = math.max(8, math.floor(seed.size * sizeScale + 0.5))
		p.baseX = math.max(12, math.min(w - p.size - 12, seed.xFrac * w))
		p.y = seed.yFrac * h
		p.speed = seed.speed * speedScale
		p.swayAmp = seed.swayAmp
		p.swayFreq = seed.swayFreq
		p.rotSpeed = seed.rotSpeed
		p.flipSpeed = seed.flipSpeed
		p.maxAlpha = math.min(1, seed.maxAlpha * alphaScale)
		p.phase = seed.phase
		p.rot = seed.rot
		p.flip = seed.flip
		if p.tex ~= nil then
			if p.tex.SetTexture then
				p.tex:SetTexture(path)
			end
			if p.tex.SetSize then
				p.tex:SetSize(p.size, p.size)
			end
		end
		i = i + 1
	end
	return true
end

local function PaintParticle(p, w, h)
	local tex = p.tex
	if tex == nil then
		return
	end
	local x = p.baseX + math.sin(p.phase) * p.swayAmp
	if x < 4 then
		x = 4
	elseif x > w - p.size - 4 then
		x = math.max(4, w - p.size - 4)
	end
	local drawY = p.y
	if S.mode == "drift" then
		drawY = p.y + math.sin(p.phase * 0.7) * 10
	end
	local drawW = p.size
	if S.tumble then
		drawW = p.size * (0.25 + 0.75 * math.abs(math.cos(p.flip)))
		if drawW < 3 then
			drawW = 3
		end
	end
	local fadeIn = h > 0 and math.min(1, math.max(0, (drawY + p.size) / (h * 0.08))) or 1
	local fadeOut = h > 0 and math.min(1, math.max(0, (h - drawY) / (h * 0.12))) or 1
	local alpha = p.maxAlpha * math.min(fadeIn, fadeOut)
	if S.pulseAlpha then
		alpha = alpha * (0.45 + 0.55 * math.abs(math.sin(p.flip)))
	end
	if tex.SetSize then
		tex:SetSize(drawW, p.size)
	end
	if tex.SetRotation then
		tex:SetRotation(p.rot)
	end
	if tex.SetAlpha then
		tex:SetAlpha(alpha)
	end
	if tex.ClearAllPoints then
		tex:ClearAllPoints()
	end
	if tex.SetPoint then
		tex:SetPoint("TOPLEFT", S.driver, "TOPLEFT", x, -drawY)
	end
	if tex.Show then
		tex:Show()
	end
end

local function ShouldRun()
	if S.driver == nil or S.host == nil then
		return false
	end
	local themeId, mspec = ActiveThemeMotion()
	if themeId == nil or mspec == nil then
		return false
	end
	if type(HuckTheme.AmbientMotion) == "function" and HuckTheme.AmbientMotion() ~= true then
		return false
	end
	if S.host.IsShown == nil or S.host:IsShown() ~= true then
		return false
	end
	if S.collapsed == true then
		return false
	end
	if HuckDashboard ~= nil and type(HuckDashboard.IsCollapsed) == "function" and HuckDashboard.IsCollapsed() == true then
		return false
	end
	if InCombatNow() then
		return false
	end
	return true
end

local function OnTick(_, elapsed)
	if not ShouldRun() then
		Motion.Sync()
		return
	end
	if type(elapsed) ~= "number" or elapsed <= 0 then
		return
	end
	local dt = elapsed
	if dt > MAX_ELAPSED then
		dt = MAX_ELAPSED
	end
	S.lastDt = dt
	S.tickCount = S.tickCount + 1
	local light = type(S.lightSpec) == "table" and S.lightSpec or DEFAULT_LIGHT
	local driftSpeed = type(light.driftSpeed) == "number" and light.driftSpeed or DEFAULT_LIGHT.driftSpeed
	S.lightPhase = S.lightPhase + (dt * (0.55 + driftSpeed * 8))
	S.shadowU = (S.shadowU + driftSpeed * dt) % 1
	S.shadowV = (S.shadowV + (driftSpeed * 0.35) * dt) % 1
	PaintAtmosphere()
	local w, h = HostDimensions()
	local i = 1
	while i <= #S.particles do
		local p = S.particles[i]
		if S.mode == "rise" then
			p.y = p.y - p.speed * dt
			if p.y < -p.size then
				p.y = h + p.size
				p.baseX = math.max(12, math.min(w - p.size - 12, p.xFrac * w))
			end
		elseif S.mode == "drift" then
			p.y = p.y - (p.speed * 0.35) * dt
			if p.y < -p.size then
				p.y = h + p.size
				p.baseX = math.max(12, math.min(w - p.size - 12, p.xFrac * w))
			end
		else
			p.y = p.y + p.speed * dt
			if p.y > h + p.size then
				p.y = -p.size
				p.baseX = math.max(12, math.min(w - p.size - 12, p.xFrac * w))
			end
		end
		p.phase = p.phase + p.swayFreq * dt
		p.rot = p.rot + p.rotSpeed * dt
		p.flip = p.flip + p.flipSpeed * dt
		PaintParticle(p, w, h)
		i = i + 1
	end
end

local function RegisterCombatEvent(frame, eventName)
	if HuckIdentity ~= nil and type(HuckIdentity.RegisterEvent) == "function" then
		HuckIdentity.RegisterEvent(frame, eventName)
		return
	end
	if frame ~= nil and type(frame.RegisterEvent) == "function" then
		pcall(frame.RegisterEvent, frame, eventName)
	end
end

local function EnsureEventFrame()
	if S.eventFrame ~= nil or type(CreateFrame) ~= "function" then
		return
	end
	local ef = CreateFrame("Frame", "HuckThemeMotionEvents")
	RegisterCombatEvent(ef, "PLAYER_REGEN_DISABLED")
	RegisterCombatEvent(ef, "PLAYER_REGEN_ENABLED")
	ef:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_REGEN_DISABLED" then
			S.inCombat = true
			Motion.Sync()
		elseif event == "PLAYER_REGEN_ENABLED" then
			S.inCombat = false
			Motion.Sync()
		end
	end)
	S.eventFrame = ef
end

function Motion.Sync()
	if S.driver == nil then
		S.running = false
		return false
	end
	local themeId, mspec = ActiveThemeMotion()
	if themeId ~= nil and mspec ~= nil then
		ApplyThemeMotionSpec(themeId, mspec)
	end
	if ShouldRun() then
		if S.driver.Show then
			S.driver:Show()
		end
		PaintAtmosphere()
		local w, h = HostDimensions()
		local i = 1
		while i <= #S.particles do
			PaintParticle(S.particles[i], w, h)
			i = i + 1
		end
		if S.driver.SetScript then
			S.driver:SetScript("OnUpdate", OnTick)
		end
		S.running = true
		return true
	end
	if S.driver.SetScript then
		S.driver:SetScript("OnUpdate", nil)
	end
	HideAtmosphere()
	HideAllParticles()
	if S.driver.Hide then
		S.driver:Hide()
	end
	S.running = false
	return false
end

function Motion.Attach(hostFrame)
	if type(hostFrame) ~= "table" or type(CreateFrame) ~= "function" then
		return nil
	end
	if S.host == hostFrame and S.driver ~= nil then
		Motion.Sync()
		return S.driver
	end
	S.host = hostFrame
	S.particles = {}
	S.shaftTex = nil
	S.shadowTex = nil
	S.lightSpec = DEFAULT_LIGHT
	S.lightPhase = 0
	S.shadowU = 0
	S.shadowV = 0
	S.boundThemeId = nil
	S.running = false
	S.tickCount = 0
	S.lastDt = 0

	local driver = CreateFrame("Frame", "HuckThemeMotionFrame", hostFrame)
	local titleH = HuckTheme and HuckTheme.TITLE_H or 44
	local tabH = HuckTheme and HuckTheme.TAB_H or 36
	local botOff = HuckTheme and HuckTheme.CONTENT_BOTTOM or 30
	driver:SetPoint("TOPLEFT", hostFrame, "TOPLEFT", 7, -titleH)
	driver:SetPoint("BOTTOMRIGHT", hostFrame, "BOTTOMRIGHT", -7, botOff)
	local hostW = hostFrame.GetWidth and hostFrame:GetWidth() or (HuckTheme and HuckTheme.WINDOW_W or 960)
	local hostH = hostFrame.GetHeight and hostFrame:GetHeight() or (HuckTheme and HuckTheme.WINDOW_H or 620)
	driver:SetSize(math.max(100, hostW - 14), math.max(100, hostH - titleH - botOff))
	if driver.EnableMouse then
		driver:EnableMouse(false)
	end
	if driver.SetClipsChildren then
		driver:SetClipsChildren(true)
	end
	if driver.SetFrameLevel and hostFrame.GetFrameLevel then
		driver:SetFrameLevel((hostFrame:GetFrameLevel() or 0) + 2)
	end
	S.driver = driver

	-- Layer 1a: Canopy / atmospheric shadows (content floor only, REPEAT + BLEND)
	local shadowTex = driver:CreateTexture(nil, "BACKGROUND")
	if shadowTex.SetDrawLayer then
		shadowTex:SetDrawLayer("BACKGROUND", 0)
	end
	shadowTex:SetPoint("TOPLEFT", driver, "TOPLEFT", 2, -tabH)
	shadowTex:SetPoint("BOTTOMRIGHT", driver, "BOTTOMRIGHT", -2, 0)
	if shadowTex.SetTexture then
		shadowTex:SetTexture(CANOPY_SHADOWS_TEXTURE, "REPEAT", "REPEAT")
	end
	if shadowTex.SetBlendMode then
		shadowTex:SetBlendMode("BLEND")
	end
	if shadowTex.Hide then
		shadowTex:Hide()
	end
	S.shadowTex = shadowTex

	-- Layer 1b: Sweeping diagonal light shafts (tabBar vista banner + content floor, ADD)
	local shaftTex = driver:CreateTexture(nil, "BACKGROUND")
	if shaftTex.SetDrawLayer then
		shaftTex:SetDrawLayer("BACKGROUND", 1)
	end
	shaftTex:SetPoint("TOPLEFT", driver, "TOPLEFT", 2, 0)
	shaftTex:SetPoint("BOTTOMRIGHT", driver, "BOTTOMRIGHT", -2, 0)
	if shaftTex.SetTexture then
		shaftTex:SetTexture(LIGHT_SHAFTS_TEXTURE)
	end
	if shaftTex.SetBlendMode then
		shaftTex:SetBlendMode("ADD")
	end
	if shaftTex.Hide then
		shaftTex:Hide()
	end
	S.shaftTex = shaftTex

	local w, h = HostDimensions()
	local i = 1
	while i <= POOL_SIZE do
		local seed = DEFAULT_SEEDS[i]
		local tex = driver:CreateTexture(nil, "BORDER")
		if tex.SetDrawLayer then
			tex:SetDrawLayer("BORDER", 0)
		end
		tex:SetSize(seed.size, seed.size)
		if tex.Hide then
			tex:Hide()
		end
		S.particles[i] = {
			tex = tex,
			path = nil,
			xFrac = seed.xFrac,
			baseX = math.max(12, math.min(w - seed.size - 12, seed.xFrac * w)),
			y = seed.yFrac * h,
			size = seed.size,
			speed = seed.speed,
			swayAmp = seed.swayAmp,
			swayFreq = seed.swayFreq,
			rotSpeed = seed.rotSpeed,
			flipSpeed = seed.flipSpeed,
			maxAlpha = seed.maxAlpha,
			phase = seed.phase,
			rot = seed.rot,
			flip = seed.flip,
		}
		i = i + 1
	end

	-- Prime initial pool textures from the active theme or first registered motion theme
	local themeId, mspec = ActiveThemeMotion()
	if themeId == nil and HuckTheme ~= nil and type(HuckTheme.ListThemes) == "function" then
		local list = HuckTheme.ListThemes()
		local li = 1
		while li <= #list do
			local candidate = HuckTheme.GetTheme(list[li].id)
			if type(candidate) == "table" and type(candidate.motion) == "table" then
				themeId = candidate.id
				mspec = candidate.motion
				break
			end
			li = li + 1
		end
	end
	if themeId ~= nil and mspec ~= nil then
		ApplyThemeMotionSpec(themeId, mspec)
	end

	if hostFrame.HookScript then
		hostFrame:HookScript("OnHide", function()
			Motion.Sync()
		end)
		hostFrame:HookScript("OnShow", function()
			Motion.Sync()
		end)
	end

	EnsureEventFrame()

	if S.themeBound ~= true and HuckTheme ~= nil and type(HuckTheme.OnThemeChanged) == "function" then
		S.themeBound = true
		HuckTheme.OnThemeChanged(function()
			Motion.Sync()
		end)
	end

	Motion.Sync()
	return driver
end

function Motion.SetCollapsed(on)
	S.collapsed = on == true
	Motion.Sync()
end

function Motion.IsRunning()
	return S.running == true
end

function Motion.Particles()
	return S.particles
end

-- Backwards-compatible alias for ElwynnMotion callers and tests
Motion.Leaves = Motion.Particles

function Motion.Atmosphere()
	return {
		shafts = S.shaftTex,
		shadows = S.shadowTex,
	}
end

function Motion.Driver()
	return S.driver
end

function Motion.Tick(elapsed)
	OnTick(S.driver, elapsed)
end

function Motion.Stats()
	return {
		running = S.running,
		themeId = S.boundThemeId,
		mode = S.mode,
		tickCount = S.tickCount,
		lastDt = S.lastDt,
		lightPhase = S.lightPhase,
		shadowU = S.shadowU,
		shadowV = S.shadowV,
		inCombat = InCombatNow(),
		poolSize = #S.particles,
	}
end

HuckThemeMotion = Motion
