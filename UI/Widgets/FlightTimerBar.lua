-- Guild Ledger: Forever - UI/Widgets/FlightTimerBar.lua
-- Voyager-Matched Floating Travel & Transit HUD Bar (Flight, Boats, Zeppelins, Deeprun Tram)
-- Features: 1:1 Voyager visual layout, smooth GPU Fade-In/Fade-Out, GPU Winter Snowfall with
-- 1px corner-tapered snowdrift & behind-bar pass-through flakes, and automatic Voyager priority yield.

local ADDON_NAME, GLF = ...
local Theme = GLF.UI and GLF.UI.Theme

local hudFrame = nil
local activeTravelData = nil
local autoHideTimer = 0

local BAR_W = 270
local BAR_H = 42

local function FormatTime(seconds)
    if GLF and GLF.FormatTime then return GLF:FormatTime(seconds) end
    seconds = math.max(0, math.floor((seconds or 0) + 0.5))
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

-- ============================================================================
-- Automatic Coexistence Priority: Yield to Voyager: Forever when active
-- ============================================================================
local function ShouldYieldToVoyager(travelData)
    if travelData and travelData.isTest then return false end
    local vf = rawget(_G, "VoyagerForever")
    if type(vf) ~= "table" then return false end
    local s = vf.db and vf.db.settings
    if travelData and travelData.kind == "flight" then
        return (not s) or (s.showFlightTimer ~= false)
    end
    return (not s) or (s.showTimerBar ~= false)
end

local function ApplyBarColors(f, mode)
    if not f or not f.bar then return end
    if mode == "flight" then
        f.bar:SetStatusBarColor(0.32, 0.72, 0.98, 0.95)
        f:SetBackdropBorderColor(0.38, 0.76, 1.00, 0.85)
    elseif mode == "boarding" or mode == "arrived" then
        f.bar:SetStatusBarColor(0.22, 0.85, 0.46, 0.95)
        f:SetBackdropBorderColor(0.22, 0.85, 0.46, 0.85)
    elseif mode == "riding" then
        f.bar:SetStatusBarColor(0.24, 0.68, 0.96, 0.95)
        f:SetBackdropBorderColor(0.30, 0.72, 0.95, 0.85)
    elseif mode == "untimed" then
        f.bar:SetStatusBarColor(0.55, 0.50, 0.30, 0.60)
        f:SetBackdropBorderColor(0.65, 0.58, 0.32, 0.75)
    else -- waiting / docking / calibrating
        f.bar:SetStatusBarColor(0.90, 0.72, 0.25, 0.95)
        f:SetBackdropBorderColor(0.90, 0.72, 0.25, 0.85)
    end
end

local function CreateTravelTimerHUD()
    local f = CreateFrame("Frame", "GLFFlightTimerBar", UIParent, "BackdropTemplate")
    f:SetSize(BAR_W, BAR_H)
    f:SetFrameStrata("MEDIUM")
    f:SetFrameLevel(10)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetClampedToScreen(true)
    f._glfFrame = true

    f:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    f:SetBackdropColor(0.06, 0.08, 0.12, 0.90)
    f:SetBackdropBorderColor(0.30, 0.72, 0.95, 0.80)

    if GLF.db and GLF.db.flightHudPos then
        local p = GLF.db.flightHudPos
        f:SetPoint(p.point or "TOP", UIParent, p.relPoint or "TOP", p.x or 0, p.y or -120)
    else
        f:SetPoint("TOP", UIParent, "TOP", 0, -120)
    end

    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        if GLF.db then
            GLF.db.flightHudPos = { point = point, relPoint = relPoint, x = x, y = y }
        end
    end)

    -- 1:1 Voyager Layout: Top Title + Bottom Full-Width StatusBar with Centered Caption
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -5)
    f.title:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -5)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)
    f.title:SetText("Travel in progress")

    local sb = CreateFrame("StatusBar", nil, f)
    sb:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 6, 6)
    sb:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 6)
    sb:SetHeight(16)
    sb:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    sb:SetStatusBarColor(0.24, 0.68, 0.96, 0.95)
    sb:SetMinMaxValues(0, 1)
    sb:SetValue(0)
    f.bar = sb

    local sbBg = sb:CreateTexture(nil, "BACKGROUND")
    sbBg:SetAllPoints(sb)
    sbBg:SetColorTexture(0.12, 0.15, 0.22, 0.85)

    f.caption = sb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.caption:SetPoint("CENTER", sb, "CENTER", 0, 0)
    f.caption:SetText("0:00")

    -- Attached bottom status pill (Deeprun Tram Track 1 / Track 2 platform indicator)
    local subPill = CreateFrame("Frame", nil, f, "BackdropTemplate")
    subPill._glfFrame = true
    subPill:SetPoint("TOP", f, "BOTTOM", 0, -4)
    subPill:SetSize(BAR_W, 22)
    subPill:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    subPill:SetBackdropColor(0.06, 0.08, 0.12, 0.92)
    subPill:SetBackdropBorderColor(0.22, 0.85, 0.46, 0.80)
    local subPillText = subPill:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    subPillText:SetPoint("CENTER", subPill, "CENTER", 0, 0)
    subPillText:SetJustifyH("CENTER")
    subPillText:SetWordWrap(false)
    subPill.text = subPillText
    subPill:Hide()
    f.subPill = subPill

    -- Smooth GPU-accelerated Fade-In & Fade-Out animations (1:1 Voyager)
    local fadeIn = f:CreateAnimationGroup()
    local fiAlpha = fadeIn:CreateAnimation("Alpha")
    fiAlpha:SetFromAlpha(0)
    fiAlpha:SetToAlpha(1)
    fiAlpha:SetDuration(0.35)
    fiAlpha:SetSmoothing("OUT")
    fadeIn:SetScript("OnFinished", function() f:SetAlpha(1) end)
    f.fadeInAnim = fadeIn

    local fadeOut = f:CreateAnimationGroup()
    local foAlpha = fadeOut:CreateAnimation("Alpha")
    foAlpha:SetFromAlpha(1)
    foAlpha:SetToAlpha(0)
    foAlpha:SetDuration(0.35)
    foAlpha:SetSmoothing("IN")
    fadeOut:SetScript("OnFinished", function()
        f:Hide()
        f:SetAlpha(1)
    end)
    f.fadeOutAnim = fadeOut

    -- ========================================================================
    -- GPU-Accelerated Winter Snowfall (1:1 Voyager Timer Bar)
    -- Top flakes accumulate a 1px corner-tapered snowdrift, while background
    -- flakes pass seamlessly BEHIND the bar and fade out BELOW it!
    -- ========================================================================
    do
        local TOP_H = 64
        local BELOW_H = 92
        local LAND_COUNT = 16
        local PASS_COUNT = 16
        local SNOW_COLORS = {
            { 0.92, 0.97, 1.00, 0.84 },
            { 0.72, 0.88, 1.00, 0.70 },
            { 1.00, 1.00, 1.00, 0.80 },
        }

        local topStrip = CreateFrame("Frame", nil, UIParent)
        topStrip:SetFrameStrata("MEDIUM")
        topStrip:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 1, -1)
        topStrip:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -1, -1)
        topStrip:SetHeight(TOP_H)
        topStrip:SetFrameLevel(12)
        topStrip:SetClipsChildren(true)
        topStrip:EnableMouse(false)
        topStrip:Hide()

        local behindStrip = CreateFrame("Frame", nil, UIParent)
        behindStrip:SetFrameStrata("MEDIUM")
        behindStrip:SetPoint("TOPLEFT", f, "TOPLEFT", -36, TOP_H)
        behindStrip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 36, -BELOW_H)
        behindStrip:SetFrameLevel(5)
        behindStrip:SetClipsChildren(true)
        behindStrip:EnableMouse(false)
        behindStrip:Hide()

        local snowDrift = CreateFrame("Frame", nil, f)
        snowDrift:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 1, -1)
        snowDrift:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -1, -1)
        snowDrift:SetHeight(12)
        snowDrift:SetFrameLevel(11)
        snowDrift:SetClipsChildren(true)
        snowDrift:EnableMouse(false)

        local snowCols, snowHeights = {}, {}
        local snowBinCount = 0
        local landFlakes, passFlakes = {}, {}
        local drainHideTimer = nil

        local function IsWinterActive()
            local st = GLF.db and GLF.db.settings
            if st and st.seasonalEffects == false then return false end
            local mode = (st and st.seasonalThemeMode) or "auto"
            if mode == "off" then return false end
            if mode == "winter" then return true end
            if not date then return false end
            local t = date("*t")
            return t and (t.month == 12 or t.month == 1)
        end

        local function IsSnowDriftEnabled()
            local st = GLF.db and GLF.db.settings
            return not (st and st.seasonalSnowDrift == false)
        end

        local function GetSnowCap(b)
            local edgeDist = math.min(b - 1, snowBinCount - b)
            local taperBins = 18
            local taper = 1.0
            if edgeDist < taperBins then
                taper = math.sin((edgeDist / taperBins) * (math.pi * 0.5))
            end
            local baseCap = 5.5 + math.sin(b * 0.065) * 1.4 + math.cos(b * 0.031) * 0.9
            return baseCap * taper
        end

        local function UpdateSnowCol(idx)
            local col = snowCols[idx]
            if not col then return end
            local h = snowHeights[idx] or 0
            if h <= 0.15 then col:Hide(); return end
            col:SetHeight(h)
            local alpha = math.min(0.95, 0.55 + (h / 7.5) * 0.40)
            col:SetVertexColor(0.93, 0.97, 1.00, alpha)
            col:Show()
        end

        local function DepositSnowAtX(landX)
            if not snowDrift:IsShown() or snowBinCount <= 0 then return end
            local idx = math.floor((landX / (BAR_W - 2)) * snowBinCount) + 1
            idx = math.max(1, math.min(snowBinCount, idx))
            local radius = 18
            for offset = -radius, radius do
                local b = idx + offset
                if b >= 1 and b <= snowBinCount then
                    local t = offset / radius
                    local w = 0.42 * math.exp(-3.2 * t * t)
                    local nh = math.min(GetSnowCap(b), (snowHeights[b] or 0) + w)
                    if nh ~= snowHeights[b] then
                        snowHeights[b] = nh
                        UpdateSnowCol(b)
                    end
                end
            end
            local lo = math.max(2, idx - radius)
            local hi = math.min(snowBinCount - 1, idx + radius)
            for b = lo, hi do
                local avg = ((snowHeights[b - 1] or 0) + (snowHeights[b] or 0) * 2 + (snowHeights[b + 1] or 0)) * 0.25
                snowHeights[b] = math.min(GetSnowCap(b), avg)
                UpdateSnowCol(b)
            end
        end

        local function InitSnowDrift(resetHeights)
            local stripW = BAR_W - 2
            snowBinCount = stripW
            for i = 1, snowBinCount do
                local col = snowCols[i]
                if not col then
                    col = snowDrift:CreateTexture(nil, "ARTWORK")
                    col:SetTexture("Interface\\Buttons\\WHITE8x8")
                    if col.SetSnapToPixelGrid then col:SetSnapToPixelGrid(true) end
                    if col.SetTexelSnappingBias then col:SetTexelSnappingBias(0) end
                    snowCols[i] = col
                end
                col:ClearAllPoints()
                col:SetPoint("BOTTOMLEFT", snowDrift, "BOTTOMLEFT", i - 1, 0)
                col:SetWidth(1)
                if resetHeights then snowHeights[i] = 0 end
                UpdateSnowCol(i)
            end
            snowDrift:Show()
        end

        local function StopBarSnow()
            if drainHideTimer then drainHideTimer:Cancel(); drainHideTimer = nil end
            for i = 1, #landFlakes do if landFlakes[i].ag then landFlakes[i].ag:Stop() end; landFlakes[i].tex:Hide() end
            for i = 1, #passFlakes do if passFlakes[i].ag then passFlakes[i].ag:Stop() end; passFlakes[i].tex:Hide() end
        end

        local function DrainBarSnow()
            local anyDraining = false
            for _, list in ipairs({ landFlakes, passFlakes }) do
                for i = 1, #list do
                    local p = list[i]
                    if p and p.ag then
                        p.draining = true
                        p.ag:SetLooping("NONE")
                        if p.ag:IsPlaying() and p.tr and (p.tr:GetProgress() or 0) > 0 then
                            anyDraining = true
                        else
                            p.ag:Stop()
                            p.tex:Hide()
                        end
                    end
                end
            end
            if drainHideTimer then drainHideTimer:Cancel(); drainHideTimer = nil end
            if not anyDraining then
                topStrip:Hide(); behindStrip:Hide()
            elseif C_Timer and C_Timer.NewTimer then
                drainHideTimer = C_Timer.NewTimer(7.5, function()
                    drainHideTimer = nil
                    if not f:IsShown() then
                        StopBarSnow()
                        topStrip:Hide(); behindStrip:Hide()
                    end
                end)
            end
        end

        local function StartBarSnow(resetDrift)
            StopBarSnow()
            if not IsWinterActive() then
                topStrip:Hide(); behindStrip:Hide(); snowDrift:Hide()
                return
            end
            topStrip:Show(); behindStrip:Show()
            if IsSnowDriftEnabled() then
                InitSnowDrift(resetDrift ~= false)
            else
                snowDrift:Hide()
            end

            local stripW = BAR_W - 2
            for i = 1, LAND_COUNT do
                local p = landFlakes[i]
                if not p then
                    local tex = topStrip:CreateTexture(nil, "OVERLAY")
                    tex:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
                    local ag = tex:CreateAnimationGroup()
                    ag:SetLooping("REPEAT")
                    local tr = ag:CreateAnimation("Translation"); tr:SetOrder(1)
                    local aIn = ag:CreateAnimation("Alpha"); aIn:SetOrder(1); aIn:SetFromAlpha(0); aIn:SetToAlpha(1)
                    local aOut = ag:CreateAnimation("Alpha"); aOut:SetOrder(1); aOut:SetFromAlpha(1); aOut:SetToAlpha(0)
                    p = { tex = tex, ag = ag, tr = tr, aIn = aIn, aOut = aOut, landX = 0, dx = 0, draining = false }
                    ag:SetScript("OnLoop", function()
                        if p.draining or not f:IsShown() then return end
                        DepositSnowAtX(p.landX)
                        local newX = 6 + math.random() * (stripW - 12)
                        p.landX = math.max(4, math.min(stripW - 4, newX + p.dx))
                        p.tex:ClearAllPoints()
                        p.tex:SetPoint("TOPLEFT", topStrip, "TOPLEFT", newX, -2)
                    end)
                    ag:SetScript("OnFinished", function()
                        if p.draining then p.tex:Hide() end
                    end)
                    landFlakes[i] = p
                end
                p.draining = false
                p.ag:SetLooping("REPEAT")
                local xPos = 6 + ((i - 0.5) / LAND_COUNT) * (stripW - 12)
                local sz = 2.2 + (((i * 23) % 11) / 10) * 1.8
                local col = SNOW_COLORS[((i - 1) % #SNOW_COLORS) + 1]
                local dur = 3.2 + (((i * 17) % 13) / 12) * 2.6
                local dx = -10 + (((i * 29) % 17) / 16) * 24
                local delay = (((i * 41) % 23) / 23) * dur
                p.dx = dx
                p.landX = math.max(4, math.min(stripW - 4, xPos + dx))
                p.tex:ClearAllPoints()
                p.tex:SetPoint("TOPLEFT", topStrip, "TOPLEFT", xPos, -2)
                p.tex:SetSize(sz, sz)
                p.tex:SetBlendMode("ADD")
                p.tex:SetVertexColor(col[1], col[2], col[3], col[4])
                p.tex:SetAlpha(0)
                p.tex:Show()
                p.tr:SetOffset(dx, -(TOP_H - 3))
                p.tr:SetDuration(dur); p.tr:SetStartDelay(delay)
                p.aIn:SetDuration(dur * 0.25); p.aIn:SetStartDelay(delay)
                p.aOut:SetDuration(dur * 0.35); p.aOut:SetStartDelay(delay + dur * 0.65)
                if f:IsShown() then p.ag:Play() end
            end

            local fullW = BAR_W + 72
            local fullDrop = TOP_H + BAR_H + BELOW_H - 12
            for i = 1, PASS_COUNT do
                local sp = passFlakes[i]
                if not sp then
                    local tex = behindStrip:CreateTexture(nil, "ARTWORK")
                    tex:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
                    local ag = tex:CreateAnimationGroup()
                    ag:SetLooping("REPEAT")
                    local tr = ag:CreateAnimation("Translation"); tr:SetOrder(1)
                    local aIn = ag:CreateAnimation("Alpha"); aIn:SetOrder(1); aIn:SetFromAlpha(0); aIn:SetToAlpha(1)
                    local aOut = ag:CreateAnimation("Alpha"); aOut:SetOrder(1); aOut:SetFromAlpha(1); aOut:SetToAlpha(0)
                    sp = { tex = tex, ag = ag, tr = tr, aIn = aIn, aOut = aOut, draining = false }
                    ag:SetScript("OnLoop", function()
                        if sp.draining or not f:IsShown() then return end
                        local newX = 12 + math.random() * (fullW - 24)
                        sp.tex:ClearAllPoints()
                        sp.tex:SetPoint("TOPLEFT", behindStrip, "TOPLEFT", newX, -4)
                    end)
                    ag:SetScript("OnFinished", function()
                        if sp.draining then sp.tex:Hide() end
                    end)
                    passFlakes[i] = sp
                end
                sp.draining = false
                sp.ag:SetLooping("REPEAT")
                local xPos = 12 + ((i - 0.5) / PASS_COUNT) * (fullW - 24)
                local sz = 2.0 + (((i * 19) % 11) / 10) * 2.0
                local col = SNOW_COLORS[((i - 1) % #SNOW_COLORS) + 1]
                local dur = 5.2 + (((i * 13) % 11) / 10) * 3.4
                local dx = -16 + (((i * 31) % 17) / 16) * 32
                local delay = (((i * 37) % 19) / 19) * dur
                sp.tex:ClearAllPoints()
                sp.tex:SetPoint("TOPLEFT", behindStrip, "TOPLEFT", xPos, -4)
                sp.tex:SetSize(sz, sz)
                sp.tex:SetBlendMode("ADD")
                sp.tex:SetVertexColor(col[1], col[2], col[3], col[4] * 0.80)
                sp.tex:SetAlpha(0)
                sp.tex:Show()
                sp.tr:SetOffset(dx, -fullDrop)
                sp.tr:SetDuration(dur); sp.tr:SetStartDelay(delay)
                sp.aIn:SetDuration(dur * 0.16); sp.aIn:SetStartDelay(delay)
                sp.aOut:SetDuration(dur * 0.34); sp.aOut:SetStartDelay(delay + dur * 0.66)
                if f:IsShown() then sp.ag:Play() end
            end
        end

        f._behindStrip = behindStrip
        f._belowBaseH = BELOW_H
        f._refreshBarSnow = StartBarSnow
        f:HookScript("OnShow", function() StartBarSnow(true) end)
        f:HookScript("OnHide", DrainBarSnow)
    end

    f:SetScript("OnUpdate", function(self, elapsed)
        if not activeTravelData or activeTravelData.isMulti then return end

        local L = GLF.L or {}
        if activeTravelData.isArrived then
            autoHideTimer = autoHideTimer + elapsed
            self.bar:SetValue(1)
            ApplyBarColors(self, "arrived")
            self.caption:SetText("|cff38D975" .. (L["TRAVEL_ARRIVED_HUD"] or "Arrived!") .. "|r")
            if autoHideTimer >= 4.0 then
                GLF.UI:HideTravelHUD()
            end
            return
        end
        autoHideTimer = 0

        local progress = 0
        local timeLeft = 0

        if activeTravelData.progress ~= nil then
            progress = math.min(1.0, math.max(0.0, activeTravelData.progress))
            timeLeft = activeTravelData.remainingSec or 0
        elseif activeTravelData.targetTime then
            timeLeft = math.max(0, activeTravelData.targetTime - GetTime())
            local dur = activeTravelData.totalDuration or 60
            progress = math.min(1.0, math.max(0.0, 1.0 - (timeLeft / dur)))
        elseif activeTravelData.startTime then
            local dur = activeTravelData.totalDuration or 120
            local elapsedSec = GetTime() - activeTravelData.startTime
            timeLeft = math.max(0, dur - elapsedSec)
            progress = math.min(1.0, math.max(0.0, elapsedSec / dur))
        elseif activeTravelData.remainingSec ~= nil then
            timeLeft = math.max(0, activeTravelData.remainingSec)
            local dur = activeTravelData.totalDuration or math.max(60, timeLeft)
            progress = math.min(1.0, math.max(0.0, 1.0 - (timeLeft / dur)))
        end

        if not self.smoothProgress then
            self.smoothProgress = progress
        else
            self.smoothProgress = self.smoothProgress + (progress - self.smoothProgress) * math.min(1.0, elapsed * 10)
        end

        local timeStr = FormatTime(math.ceil(timeLeft))

        if activeTravelData.isCalibrating then
            self.bar:SetValue(0.35)
            ApplyBarColors(self, "waiting")
            self.caption:SetText(activeTravelData.caption or (L["TRAVEL_CALIBRATING_HUD"] or "Calibrating timetable..."))
        elseif activeTravelData.isDocking then
            self.bar:SetValue(1)
            ApplyBarColors(self, "waiting")
            self.caption:SetText(L["TRAVEL_DOCKING_HUD"] or "Docking...")
        elseif activeTravelData.isWait then
            if not activeTravelData.isTimed then
                local waitSec = activeTravelData.totalDuration or 120
                self.bar:SetValue(0.20)
                ApplyBarColors(self, "untimed")
                self.caption:SetText(string.format(L["TRAVEL_WAITING_EST_FMT"] or "Waiting (~%s)", FormatTime(waitSec)))
            elseif activeTravelData.isBoarding then
                self.bar:SetValue(self.smoothProgress)
                ApplyBarColors(self, "boarding")
                self.caption:SetText(string.format(L["TRAVEL_LEAVES_SHORT_FMT"] or "Departs: %s", timeStr))
            else
                self.bar:SetValue(self.smoothProgress)
                ApplyBarColors(self, "waiting")
                self.caption:SetText(string.format(L["TRAVEL_ARRIVES_SHORT_FMT"] or "Arrives: %s", timeStr))
            end
        else
            self.bar:SetValue(self.smoothProgress)
            if timeLeft <= 0 and (activeTravelData.isAirborne or activeTravelData.isRiding) then
                ApplyBarColors(self, "waiting")
                self.caption:SetText(L["TRAVEL_LANDING_HUD"] or "Landing...")
            elseif activeTravelData.kind == "flight" then
                ApplyBarColors(self, "flight")
                local prefix = activeTravelData.isEstimate and "~" or ""
                self.caption:SetText(prefix .. timeStr)
            else
                ApplyBarColors(self, "riding")
                local prefix = activeTravelData.isEstimate and "~" or ""
                self.caption:SetText(prefix .. timeStr)
            end
        end

        if timeLeft <= 0 and not activeTravelData.isWait and not activeTravelData.isRiding and activeTravelData.kind ~= "flight" then
            ApplyBarColors(self, "arrived")
            self.caption:SetText(L["TRAVEL_ARRIVED_HUD"] or "Arrived!")
        end
    end)

    if Theme and Theme.ApplyFontToHierarchy then
        Theme:ApplyFontToHierarchy(f)
    end

    f:Hide()
    return f
end

local function ShowFrameSmooth(f)
    local wasHiddenOrFadingOut = (not f:IsShown()) or (f.fadeOutAnim and f.fadeOutAnim:IsPlaying())
    if f.fadeOutAnim and f.fadeOutAnim:IsPlaying() then
        f.fadeOutAnim:Stop()
    end
    if wasHiddenOrFadingOut then
        f:SetAlpha(0)
        f:Show()
        if f.fadeInAnim then f.fadeInAnim:Play() else f:SetAlpha(1) end
    elseif not f:IsShown() then
        f:SetAlpha(1)
        f:Show()
    end
end

function GLF.UI:ShowTravelHUD(travelData)
    if not travelData then return end
    if GLF.db and GLF.db.settings and GLF.db.settings.enableFlightHUD == false then
        return
    end
    if ShouldYieldToVoyager(travelData) then
        if hudFrame and hudFrame:IsShown() then
            self:HideTravelHUD()
        end
        return
    end
    if not hudFrame then
        hudFrame = CreateTravelTimerHUD()
    end

    if travelData.remainingSec and not travelData.targetTime then
        travelData.targetTime = GetTime() + travelData.remainingSec
    end

    activeTravelData = travelData
    autoHideTimer = 0
    hudFrame.smoothProgress = nil

    local L = GLF.L or {}
    local title = travelData.title or travelData.toName or (L["TRAVEL_IN_PROGRESS"] or "Travel in progress")
    hudFrame.title:SetText(title)

    ShowFrameSmooth(hudFrame)
end

local function ApplySubPill(frame, travelData)
    if not (frame and frame.subPill) then return end
    if travelData and travelData.subPillText and travelData.subPillText ~= "" then
        frame.subPill.text:SetText(travelData.subPillText)
        local textW = frame.subPill.text:GetStringWidth() or 240
        frame.subPill:SetWidth(math.max(BAR_W, math.min(420, textW + 22)))
        local bCol = travelData.subPillBorder or { 0.22, 0.85, 0.46, 0.80 }
        frame.subPill:SetBackdropBorderColor(bCol[1], bCol[2], bCol[3], bCol[4] or 0.85)
        frame.subPill:Show()
    else
        frame.subPill:Hide()
    end
end

function GLF.UI:UpdateTravelHUD(travelData)
    if not travelData then return end
    if ShouldYieldToVoyager(travelData) then
        if hudFrame and hudFrame:IsShown() then
            self:HideTravelHUD()
        end
        return
    end
    if activeTravelData and hudFrame and hudFrame:IsShown() then
        if (activeTravelData.isRiding or activeTravelData.isArrived) and travelData.isWait and not travelData.isRiding then
            return
        end

        local phaseChanged = (activeTravelData.isBoarding ~= (travelData.isBoarding or false))
            or (activeTravelData.isRiding ~= (travelData.isRiding or false))
            or (travelData.title and activeTravelData.title ~= travelData.title)
        if phaseChanged then
            hudFrame.smoothProgress = nil
        end

        if travelData.isRiding then
            activeTravelData.isWait = false
            activeTravelData.isBoarding = false
            activeTravelData.isRiding = true
        elseif travelData.isWait then
            activeTravelData.isRiding = false
            activeTravelData.isWait = true
            activeTravelData.isBoarding = travelData.isBoarding or false
        end

        local wasCalibrating = activeTravelData.isCalibrating
        if travelData.remainingSec then
            local currentTarget = activeTravelData.targetTime or 0
            local newTarget = GetTime() + travelData.remainingSec
            if wasCalibrating or math.abs(currentTarget - newTarget) > 1.5 then
                activeTravelData.targetTime = newTarget
            end
        end
        activeTravelData.isCalibrating = travelData.isCalibrating or false
        activeTravelData.isDocking = travelData.isDocking or false
        for k, v in pairs(travelData) do
            if k ~= "targetTime" then
                activeTravelData[k] = v
            end
        end
        if travelData.title then
            hudFrame.title:SetText(travelData.title)
        end
        ApplySubPill(hudFrame, travelData)
    else
        self:ShowTravelHUD(travelData)
        if hudFrame then ApplySubPill(hudFrame, travelData) end
    end
end

function GLF.UI:HideTravelHUD(expectedKind)
    if hudFrame then
        if expectedKind and activeTravelData and activeTravelData.kind ~= expectedKind then
            return
        end
        if hudFrame:IsShown() and not (hudFrame.fadeOutAnim and hudFrame.fadeOutAnim:IsPlaying()) then
            if hudFrame.fadeInAnim and hudFrame.fadeInAnim:IsPlaying() then
                hudFrame.fadeInAnim:Stop()
            end
            if hudFrame.fadeOutAnim then
                hudFrame.fadeOutAnim:Play()
            else
                hudFrame:Hide()
            end
        end
    end
    activeTravelData = nil
    autoHideTimer = 0
end

function GLF.UI:IsTravelHUDActive(expectedKind)
    if hudFrame and hudFrame:IsShown() and activeTravelData then
        if not expectedKind then return true end
        if expectedKind == "transit" then
            return (activeTravelData.kind ~= "flight")
        end
        return (activeTravelData.kind == expectedKind)
    end
    return false
end

function GLF.UI:RefreshTravelHUDSnow(resetDrift)
    if hudFrame and hudFrame._refreshBarSnow and hudFrame:IsShown() then
        hudFrame._refreshBarSnow(resetDrift)
    end
end

-- Backward compatibility for FlightTracker
function GLF.UI:ShowFlightTimerHUD(flightData)
    if not flightData then return end
    local L = GLF.L or {}
    self:ShowTravelHUD({
        kind = "flight",
        title = flightData.toName and string.format("%s -> %s", L["TRAVEL_KIND_FLIGHT"] or "Flight", flightData.toName) or (L["TRAVEL_IN_PROGRESS"] or "Travel in progress"),
        totalDuration = flightData.totalDuration or 120,
        startTime = flightData.startTime or GetTime(),
        isEstimate = flightData.isEstimate,
        isTest = flightData.isTest,
    })
end

function GLF.UI:HideFlightTimerHUD()
    self:HideTravelHUD("flight")
end

-- ============================================================================
-- Stacked 1..3 Multi-Bar Mode (1:1 Voyager Auberdine / Menethil / Zeppelin Towers)
-- ============================================================================
local extraBars = {}

local function CreateSubBar(parent, idx)
    if extraBars[idx] then return extraBars[idx] end
    local sf = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    sf:SetSize(BAR_W, BAR_H)
    sf:SetPoint("TOP", parent, "BOTTOM", 0, -4 - (idx - 2) * (BAR_H + 4))
    sf:SetFrameLevel(10)
    sf:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    sf:SetBackdropColor(0.06, 0.08, 0.12, 0.90)
    sf:SetBackdropBorderColor(0.90, 0.72, 0.25, 0.85)

    sf.title = sf:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    sf.title:SetPoint("TOPLEFT", sf, "TOPLEFT", 8, -5)
    sf.title:SetPoint("TOPRIGHT", sf, "TOPRIGHT", -8, -5)
    sf.title:SetJustifyH("LEFT")
    sf.title:SetWordWrap(false)

    local sb = CreateFrame("StatusBar", nil, sf)
    sb:SetPoint("BOTTOMLEFT", sf, "BOTTOMLEFT", 6, 6)
    sb:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", -6, 6)
    sb:SetHeight(16)
    sb:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    sb:SetMinMaxValues(0, 1)
    sb:SetValue(0)
    sf.bar = sb

    local sbBg = sb:CreateTexture(nil, "BACKGROUND")
    sbBg:SetAllPoints(sb)
    sbBg:SetColorTexture(0.12, 0.15, 0.22, 0.85)

    sf.caption = sb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sf.caption:SetPoint("CENTER", sb, "CENTER", 0, 0)

    local fIn = sf:CreateAnimationGroup()
    local aIn = fIn:CreateAnimation("Alpha")
    aIn:SetFromAlpha(0); aIn:SetToAlpha(1); aIn:SetDuration(0.25); aIn:SetSmoothing("OUT")
    fIn:SetScript("OnFinished", function() sf:SetAlpha(1) end)
    sf.fadeInAnim = fIn

    local fOut = sf:CreateAnimationGroup()
    local aOut = fOut:CreateAnimation("Alpha")
    aOut:SetFromAlpha(1); aOut:SetToAlpha(0); aOut:SetDuration(0.25); aOut:SetSmoothing("IN")
    fOut:SetScript("OnFinished", function() sf:Hide(); sf:SetAlpha(1) end)
    sf.fadeOutAnim = fOut

    sf:Hide()
    if Theme and Theme.ApplyFontToHierarchy then Theme:ApplyFontToHierarchy(sf) end
    extraBars[idx] = sf
    return sf
end

local function ApplyStaticBarVisuals(targetFrame, info)
    targetFrame.title:SetText(info.title or "")
    targetFrame.caption:SetText(info.caption or "")
    local progress = info.progress
    if progress == nil then
        local total = math.max(1, info.totalDuration or 60)
        local rem = math.max(0, info.remainingSec or 0)
        progress = math.min(1.0, math.max(0.0, 1.0 - (rem / total)))
    end
    targetFrame.bar:SetValue(progress)
    if info.kind == "flight" then
        ApplyBarColors(targetFrame, "flight")
    elseif info.isBoarding then
        ApplyBarColors(targetFrame, "boarding")
    elseif info.isRiding then
        ApplyBarColors(targetFrame, "riding")
    elseif info.isTimed == false then
        ApplyBarColors(targetFrame, "untimed")
    else
        ApplyBarColors(targetFrame, "waiting")
    end
end

function GLF.UI:UpdateMultiTravelHUD(items)
    if not items or #items == 0 then return end
    if GLF.db and GLF.db.settings and GLF.db.settings.enableFlightHUD == false then return end
    local first = items[1]
    if ShouldYieldToVoyager(first) then
        if hudFrame and hudFrame:IsShown() then self:HideTravelHUD() end
        return
    end
    if not hudFrame then
        hudFrame = CreateTravelTimerHUD()
    end

    -- Keep activeTravelData tagged as multi-bar so IsTravelHUDActive("transit") stays true while OnUpdate yields
    activeTravelData = { kind = first.kind or "boat", isMulti = true }
    autoHideTimer = 0

    for idx, sf in pairs(extraBars) do
        if idx > #items and sf:IsShown() then
            if sf.fadeInAnim and sf.fadeInAnim:IsPlaying() then sf.fadeInAnim:Stop() end
            if sf.fadeOutAnim and not sf.fadeOutAnim:IsPlaying() then
                sf.fadeOutAnim:Play()
            elseif not sf.fadeOutAnim then
                sf:Hide()
            end
        end
    end

    ApplyStaticBarVisuals(hudFrame, first)
    if hudFrame._behindStrip and hudFrame._belowBaseH then
        local extraStackH = math.max(0, #items - 1) * (BAR_H + 4)
        hudFrame._behindStrip:ClearAllPoints()
        hudFrame._behindStrip:SetPoint("TOPLEFT", hudFrame, "TOPLEFT", -36, 64)
        hudFrame._behindStrip:SetPoint("BOTTOMRIGHT", hudFrame, "BOTTOMRIGHT", 36, -(hudFrame._belowBaseH + extraStackH))
    end

    for i = 2, #items do
        local sf = CreateSubBar(hudFrame, i)
        ApplyStaticBarVisuals(sf, items[i])
        local wasHidden = (not sf:IsShown()) or (sf.fadeOutAnim and sf.fadeOutAnim:IsPlaying())
        if sf.fadeOutAnim and sf.fadeOutAnim:IsPlaying() then sf.fadeOutAnim:Stop() end
        if wasHidden then
            sf:SetAlpha(0)
            sf:Show()
            if sf.fadeInAnim then sf.fadeInAnim:Play() else sf:SetAlpha(1) end
        end
    end

    if #items == 1 then
        ApplySubPill(hudFrame, first)
    elseif hudFrame.subPill then
        hudFrame.subPill:Hide()
    end

    ShowFrameSmooth(hudFrame)
end

-- Ensure single-bar ShowTravelHUD hides any leftover stacked sub-bars
local origShowTravelHUD = GLF.UI.ShowTravelHUD
function GLF.UI:ShowTravelHUD(travelData)
    for _, sf in pairs(extraBars) do
        if sf:IsShown() then sf:Hide() end
    end
    if hudFrame and hudFrame._behindStrip and hudFrame._belowBaseH then
        hudFrame._behindStrip:ClearAllPoints()
        hudFrame._behindStrip:SetPoint("TOPLEFT", hudFrame, "TOPLEFT", -36, 64)
        hudFrame._behindStrip:SetPoint("BOTTOMRIGHT", hudFrame, "BOTTOMRIGHT", 36, -hudFrame._belowBaseH)
    end
    return origShowTravelHUD(self, travelData)
end

-- ============================================================================
-- Multi-Hub Numbered Pier Minimap Badges (1 / 2 / 3) — 1:1 Voyager Parity
-- Auberdine (1/2/3), Menethil (1/2), Orgrimmar (1/2), Undercity (1/2), Grom'gol (1/2)
-- Automatically yields when Voyager: Forever is active so badges never duplicate.
-- ============================================================================
local HUB_PIER_GROUPS = {
    {
        inst = 1, cx = 6500, cy = 800, radius = 500,
        piers = {
            { num = "1", wx = 6406.2, wy = 823.1, serviceId = "boat-auberdine-menethil",  side = "a", label = "Menethil Harbor (-> Southshore)", kind = "boat" },
            { num = "2", wx = 6548.3, wy = 942.2, serviceId = "boat-stormwind-auberdine", side = "b", label = "Stormwind Harbor", kind = "boat" },
            { num = "3", wx = 6594.4, wy = 759.8, serviceId = "boat-auberdine-ruttheran", side = "a", label = "Rut'theran Village", kind = "boat" },
        },
    },
    {
        inst = 0, cx = -3810, cy = -640, radius = 500,
        piers = {
            { num = "1", wx = -3709.5, wy = -575.1, serviceId = "boat-menethil-southshore", side = "a", label = "Southshore (-> Auberdine)", kind = "boat" },
            { num = "2", wx = -3905.2, wy = -585.8, serviceId = "boat-menethil-theramore",  side = "a", label = "Theramore", kind = "boat" },
        },
    },
    {
        inst = 1, cx = 1344, cy = -4650, radius = 350,
        piers = {
            { num = "1", wx = 1331.0, wy = -4649.6, serviceId = "zeppelin-orgrimmar-undercity", side = "a", label = "Undercity", kind = "zeppelin" },
            { num = "2", wx = 1354.0, wy = -4642.7, serviceId = "zeppelin-orgrimmar-gromgol",   side = "a", label = "Grom'gol",  kind = "zeppelin" },
        },
    },
    {
        inst = 0, cx = 2060, cy = 265, radius = 350,
        piers = {
            { num = "1", wx = 2064.0, wy = 288.6, serviceId = "zeppelin-orgrimmar-undercity", side = "b", label = "Orgrimmar", kind = "zeppelin" },
            { num = "2", wx = 2054.7, wy = 241.6, serviceId = "zeppelin-undercity-gromgol",   side = "a", label = "Grom'gol",  kind = "zeppelin" },
        },
    },
    {
        inst = 0, cx = -12430, cy = 212, radius = 350,
        piers = {
            { num = "1", wx = -12441.2, wy = 215.2, serviceId = "zeppelin-orgrimmar-gromgol", side = "b", label = "Orgrimmar", kind = "zeppelin" },
            { num = "2", wx = -12417.8, wy = 208.2, serviceId = "zeppelin-undercity-gromgol", side = "b", label = "Undercity", kind = "zeppelin" },
        },
    },
}

local MINIMAP_RADII = { [0] = 150, [1] = 120, [2] = 90, [3] = 60, [4] = 40, [5] = 25 }
local hubMMFrame, hubBadges, hoveredHubBadge, hoveredHubPier, hubTooltipTicker = nil, nil, nil, nil, nil

local function GetMinimapRadius()
    if C_Minimap and C_Minimap.GetViewRadius then
        local r = C_Minimap.GetViewRadius()
        if r and r > 0 then return r end
    end
    local z = (Minimap and Minimap.GetZoom and Minimap:GetZoom()) or 0
    return MINIMAP_RADII[z] or 90
end

local function CreatePierBadge(parent, numText)
    local b = CreateFrame("Frame", nil, parent)
    b:SetSize(16, 16)
    local ring = b:CreateTexture(nil, "BORDER")
    ring:SetAllPoints()
    ring:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    ring:SetVertexColor(0.05, 0.07, 0.12, 0.95)
    local bg = b:CreateTexture(nil, "ARTWORK")
    bg:SetPoint("TOPLEFT", 1.5, -1.5)
    bg:SetPoint("BOTTOMRIGHT", -1.5, 1.5)
    bg:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    bg:SetVertexColor(0.85, 0.68, 0.25, 0.92)
    b.bg = bg
    local txt = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if Theme and Theme.ApplyFont then Theme:ApplyFont(txt, 10) end
    txt:SetPoint("CENTER", 0, 0)
    txt:SetText(numText)
    b.txt = txt
    b:Hide()
    return b
end

local function RefreshHubBadgeTooltip()
    if not hoveredHubBadge or not hoveredHubPier or not GameTooltip:IsOwned(hoveredHubBadge) then
        hoveredHubBadge, hoveredHubPier = nil, nil
        if hubTooltipTicker then
            hubTooltipTicker:Cancel()
            hubTooltipTicker = nil
        end
        return
    end
    local L = GLF.L or {}
    local p = hoveredHubPier
    GameTooltip:ClearLines()
    local kindLbl = (p.kind == "zeppelin") and (L["TRAVEL_KIND_ZEPPELIN"] or "Zeppelin") or (L["TRAVEL_KIND_BOAT"] or "Boat")
    GameTooltip:AddLine(string.format("|cffE5B842[%s]|r |cffFFFFFF%s -> %s|r", p.num, kindLbl, p.label))
    local tm = GLF.Modules and GLF.Modules.TransitManager
    if tm and tm.GetNextArrival then
        local arrSec, depSec, isTimed = tm:GetNextArrival(p.kind, p.serviceId, p.side)
        if isTimed and arrSec ~= nil then
            if arrSec == 0 then
                GameTooltip:AddLine("|cff38D975" .. string.format(L["TRAVEL_BOARDING_FMT"] or "Boarding! Departs in: %s", FormatTime(depSec or 0)) .. "|r")
            else
                GameTooltip:AddLine("|cff66CCFF" .. string.format(L["TRAVEL_ARRIVES_DEP_FMT"] or "Arrives: %s (Departs: %s)", FormatTime(arrSec), FormatTime(depSec or arrSec)) .. "|r")
            end
        else
            GameTooltip:AddLine("|cff8892A0" .. (L["TRAVEL_NO_DATA"] or "No timetable data") .. "|r")
        end
    end
    GameTooltip:Show()
end

local function EnsureHubMinimapBadges()
    if hubMMFrame or not Minimap then return end
    hubMMFrame = CreateFrame("Frame", nil, Minimap)
    hubMMFrame:SetAllPoints(Minimap)
    hubMMFrame:SetFrameLevel((Minimap:GetFrameLevel() or 5) + 8)
    hubMMFrame:EnableMouse(false)
    hubBadges = {}
    for i = 1, 4 do
        local b = CreatePierBadge(hubMMFrame, tostring(i))
        b:EnableMouse(true)
        b:SetScript("OnEnter", function(self)
            if not self._pierData then return end
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            hoveredHubBadge = self
            hoveredHubPier = self._pierData
            RefreshHubBadgeTooltip()
            if not hubTooltipTicker and C_Timer and C_Timer.NewTicker then
                hubTooltipTicker = C_Timer.NewTicker(1.0, RefreshHubBadgeTooltip)
            end
        end)
        b:SetScript("OnLeave", function(self)
            if hoveredHubBadge == self then
                hoveredHubBadge, hoveredHubPier = nil, nil
            end
            if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        end)
        hubBadges[i] = b
    end

    local acc = 0
    hubMMFrame:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        if acc < 0.12 then return end
        acc = 0

        -- Yield cleanly if Voyager: Forever is active with pier badges enabled
        local vf = rawget(_G, "VoyagerForever")
        if type(vf) == "table" and (not vf.db or not vf.db.settings or vf.db.settings.showMinimapPierBadges ~= false) then
            for i = 1, #hubBadges do hubBadges[i]:Hide() end
            return
        end
        if GLF.db and GLF.db.settings and GLF.db.settings.tramMinimapTracks == false then
            for i = 1, #hubBadges do hubBadges[i]:Hide() end
            return
        end
        if not UnitPosition then return end
        local ok, px, py, _, inst = pcall(UnitPosition, "player")
        if not ok or type(px) ~= "number" or type(py) ~= "number" then
            for i = 1, #hubBadges do hubBadges[i]:Hide() end
            return
        end

        local activeGroup = nil
        for _, grp in ipairs(HUB_PIER_GROUPS) do
            if grp.inst == inst then
                local dcx, dcy = px - grp.cx, py - grp.cy
                if (dcx * dcx + dcy * dcy) <= (grp.radius * grp.radius) then
                    activeGroup = grp
                    break
                end
            end
        end
        if not activeGroup then
            for i = 1, #hubBadges do hubBadges[i]:Hide() end
            return
        end

        local mmRadius = (Minimap:GetWidth() or 140) * 0.5
        local viewRadius = GetMinimapRadius()
        if viewRadius <= 0 then return end
        local scale = mmRadius / viewRadius
        local maxR2 = (mmRadius - 8) * (mmRadius - 8)
        local isRotating = GetCVar and GetCVar("rotateMinimap") == "1"
        local facing = (isRotating and GetPlayerFacing and GetPlayerFacing()) or 0
        local cosF = isRotating and math.cos(facing) or 1
        local sinF = isRotating and math.sin(facing) or 0
        local tm = GLF.Modules and GLF.Modules.TransitManager

        for i = 1, #hubBadges do
            local p = activeGroup.piers[i]
            local badge = hubBadges[i]
            if p then
                local sx = (py - p.wy) * scale
                local sy = (p.wx - px) * scale
                if isRotating then
                    sx, sy = sx * cosF + sy * sinF, -sx * sinF + sy * cosF
                end
                if (sx * sx + sy * sy) <= maxR2 then
                    badge:ClearAllPoints()
                    badge:SetPoint("CENTER", Minimap, "CENTER", sx, sy)
                    badge.txt:SetText(p.num)
                    badge._pierData = p
                    local isBoarding = false
                    if tm and tm.GetNextArrival then
                        local arrSec, _, isTimed = tm:GetNextArrival(p.kind, p.serviceId, p.side)
                        if isTimed and arrSec == 0 then isBoarding = true end
                    end
                    if isBoarding then
                        badge.bg:SetVertexColor(0.22, 0.88, 0.45, 0.95)
                    else
                        badge.bg:SetVertexColor(0.85, 0.68, 0.25, 0.92)
                    end
                    badge:Show()
                else
                    badge:Hide()
                end
            else
                badge:Hide()
            end
        end
    end)
end

local hubInitEv = CreateFrame("Frame")
hubInitEv:RegisterEvent("PLAYER_LOGIN")
hubInitEv:SetScript("OnEvent", function(self)
    EnsureHubMinimapBadges()
    self:UnregisterAllEvents()
end)
