-- Guild Ledger: Forever - UI/Widgets/FlightTimerBar.lua
-- Modern Floating Travel & Transit HUD Bar (Flight, Boats, Zeppelins, Deeprun Tram)
-- Progress, Destination, ETA countdown, Status, Drag-to-Position

local ADDON_NAME, GLF = ...
local Theme = GLF.UI and GLF.UI.Theme
local Widgets = GLF.UI and GLF.UI.Widgets

local hudFrame = nil
local activeTravelData = nil
local updateThrottle = 0
local autoHideTimer = 0

local function FormatTime(seconds)
    if GLF and GLF.FormatTime then return GLF:FormatTime(seconds) end
    seconds = math.max(0, math.floor((seconds or 0) + 0.5))
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

local ICON_MAP = {
    tram = "Interface\\Icons\\INV_Misc_Gear_01",
    boat = "Interface\\Icons\\INV_Misc_Toy_07",
    zeppelin = "Interface\\Icons\\Ability_Vehicle_LaunchPlayer",
    airship = "Interface\\Icons\\Ability_Vehicle_LaunchPlayer",
    lift = "Interface\\Icons\\Ability_Racial_BearForm",
}

local function GetTravelIcon(kind)
    if ICON_MAP[kind] then
        return ICON_MAP[kind]
    end
    local isHorde = (UnitFactionGroup and UnitFactionGroup("player") == "Horde")
    return isHorde and "Interface\\Icons\\Ability_Mount_Wyvern_01" or "Interface\\Icons\\Ability_Mount_Gryphon_01"
end

local function CreateTravelTimerHUD()
    local f = CreateFrame("Frame", "GLFFlightTimerBar", UIParent)
    f:SetSize(420, 46)
    f:SetPoint("TOP", UIParent, "TOP", 0, -140)
    f:SetFrameStrata("MEDIUM")
    f:SetFrameLevel(60)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    f._glfFrame = true

    if Theme and Theme.ApplyPanelStyle then
        Theme:ApplyPanelStyle(f, { 0.08, 0.09, 0.13, 0.95 }, Theme.borderGold)
    end

    -- Icon
    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetSize(28, 28)
    icon:SetPoint("LEFT", f, "LEFT", 8, 0)
    icon:SetTexture(GetTravelIcon("flight"))
    f.icon = icon

    -- Top Row: Time & Percent / Status Text (Right side)
    local timeText = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    timeText:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -7)
    timeText:SetHeight(16)
    timeText:SetJustifyH("RIGHT")
    timeText:SetTextColor(Theme and Theme.gold and Theme.gold[1] or 1, Theme and Theme.gold and Theme.gold[2] or 0.85, 0)
    timeText:SetText("00:00")
    f.timeText = timeText

    -- Top Row: Destination / Title Text (Left side, bounded before timeText)
    local destText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    destText:SetPoint("TOPLEFT", f, "TOPLEFT", 44, -7)
    destText:SetPoint("TOPRIGHT", timeText, "TOPLEFT", -8, 0)
    destText:SetHeight(16)
    destText:SetJustifyH("LEFT")
    destText:SetWordWrap(false)
    destText:SetText("Travel in progress")
    f.destText = destText

    -- Bottom Row: Progress Bar Background (strictly below text row, 6px clear gap)
    local barBg = CreateFrame("Frame", nil, f)
    barBg:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 44, 7)
    barBg:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 7)
    barBg:SetHeight(10)
    if Theme and Theme.ApplyPanelStyle then
        Theme:ApplyPanelStyle(barBg, { 0.05, 0.06, 0.08, 0.90 }, Theme.borderSubtle)
    end
    f.barBg = barBg

    -- Progress Fill Texture
    local fill = barBg:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("LEFT", barBg, "LEFT", 1, 0)
    fill:SetHeight(8)
    fill:SetWidth(1)
    fill:SetColorTexture(0.20, 0.65, 0.90, 0.90)
    f.fill = fill

    -- Attached bottom status pill (e.g. Deeprun Tram Track 1 / Track 2 live platform indicator)
    local subPill = CreateFrame("Frame", nil, f)
    subPill._glfFrame = true
    subPill:SetPoint("TOP", f, "BOTTOM", 0, -2)
    subPill:SetSize(380, 20)
    if Theme and Theme.ApplyPanelStyle then
        Theme:ApplyPanelStyle(subPill, { 0.05, 0.07, 0.11, 0.92 }, { 0.22, 0.90, 0.50, 0.75 })
    end
    local subPillText = subPill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if Theme and Theme.ApplyFont then Theme:ApplyFont(subPillText, 11) end
    subPillText:SetPoint("CENTER", subPill, "CENTER", 0, 0)
    subPillText:SetJustifyH("CENTER")
    subPillText:SetWordWrap(false)
    subPill.text = subPillText
    subPill:Hide()
    f.subPill = subPill

    f:SetScript("OnUpdate", function(self, elapsed)
        if not activeTravelData then return end

        local L = GLF.L or {}
        if activeTravelData.isArrived then
            autoHideTimer = autoHideTimer + elapsed
            self.fill:SetWidth(math.max(1, (self.barBg:GetWidth() or 240) - 2))
            self.fill:SetColorTexture(0.22, 0.85, 0.45, 0.90)
            self.timeText:SetText("|cff38D975" .. (L["TRAVEL_ARRIVED_HUD"] or "Arrived!") .. "|r")
            if autoHideTimer >= 4.0 then
                GLF.UI:HideTravelHUD()
            end
            return
        end
        autoHideTimer = 0

        local maxW = math.max(1, (self.barBg:GetWidth() or 240) - 2)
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

        -- 60 FPS smooth progress animation (lerp interpolation)
        if not self.smoothProgress then
            self.smoothProgress = progress
        else
            self.smoothProgress = self.smoothProgress + (progress - self.smoothProgress) * math.min(1.0, elapsed * 10)
        end

        self.fill:SetWidth(math.max(1, maxW * self.smoothProgress))

        local timeStr = FormatTime(math.ceil(timeLeft))

        if activeTravelData.isCalibrating then
            self.timeText:SetText(string.format("|cffE5B842%s|r", activeTravelData.caption or (L["TRAVEL_CALIBRATING_HUD"] or "Calibrating timetable...")))
            self.fill:SetColorTexture(0.85, 0.70, 0.20, 0.75)
        elseif activeTravelData.isDocking then
            self.timeText:SetText("|cffFFD700" .. (L["TRAVEL_DOCKING_HUD"] or "Docking...") .. "|r")
            self.fill:SetColorTexture(0.85, 0.70, 0.20, 0.90)
        elseif activeTravelData.isWait then
            if not activeTravelData.isTimed then
                -- Untimed waiting: calm visual state with service's real average wait time
                local waitSec = activeTravelData.totalDuration or 120
                self.timeText:SetText("|cffA0AEC0" .. string.format(L["TRAVEL_WAITING_EST_FMT"] or "Waiting (~%s)", FormatTime(waitSec)) .. "|r")
                self.fill:SetWidth(math.max(1, maxW * 0.20))
                self.fill:SetColorTexture(0.70, 0.60, 0.30, 0.50)
            elseif activeTravelData.isBoarding then
                self.timeText:SetText("|cff38D975" .. string.format(L["TRAVEL_LEAVES_SHORT_FMT"] or "Departs: %s", timeStr) .. "|r")
                self.fill:SetColorTexture(0.22, 0.85, 0.45, 0.90)
            else
                self.timeText:SetText("|cffFFD700" .. string.format(L["TRAVEL_ARRIVES_SHORT_FMT"] or "Arrives: %s", timeStr) .. "|r")
                self.fill:SetColorTexture(0.85, 0.70, 0.20, 0.90)
            end
        else
            if timeLeft <= 0 and (activeTravelData.isAirborne or activeTravelData.isRiding) then
                self.timeText:SetText("|cffFFD700" .. (L["TRAVEL_LANDING_HUD"] or "Landing...") .. "|r")
                self.fill:SetColorTexture(0.85, 0.70, 0.20, 0.90)
            else
                local pctStr = string.format("%d%%", math.floor(progress * 100))
                local prefix = activeTravelData.isEstimate and "~" or ""
                self.timeText:SetText(string.format("|cff66CCFF%s%s|r |cffA0AEC0(%s)|r", prefix, timeStr, pctStr))
                self.fill:SetColorTexture(0.20, 0.65, 0.90, 0.90)
            end
        end

        if timeLeft <= 0 and not activeTravelData.isWait and not activeTravelData.isRiding then
            self.timeText:SetText("|cff38D975" .. (L["TRAVEL_ARRIVED_HUD"] or "Arrived!") .. "|r")
        end
    end)

    if Theme and Theme.ApplyFontToHierarchy then
        Theme:ApplyFontToHierarchy(f)
    end

    f:Hide()
    return f
end

function GLF.UI:ShowTravelHUD(travelData)
    if not travelData then return end
    if GLF.db and GLF.db.settings and GLF.db.settings.enableFlightHUD == false then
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

    local initProgress = travelData.progress
    if not initProgress then
        if travelData.remainingSec and travelData.totalDuration and travelData.totalDuration > 0 then
            initProgress = math.min(1.0, math.max(0.0, 1.0 - (travelData.remainingSec / travelData.totalDuration)))
        else
            initProgress = 0
        end
    end
    hudFrame.smoothProgress = initProgress

    local iconTexture = GetTravelIcon(travelData.kind)
    hudFrame.icon:SetTexture(iconTexture)

    local L = GLF.L or {}
    local title = travelData.title or travelData.toName or (L["TRAVEL_IN_PROGRESS"] or "Travel in progress")
    hudFrame.destText:SetText(title)

    hudFrame.smoothProgress = nil
    hudFrame:Show()
end

local function ApplySubPill(frame, travelData)
    if not (frame and frame.subPill) then return end
    if travelData and travelData.subPillText and travelData.subPillText ~= "" then
        frame.subPill.text:SetText(travelData.subPillText)
        local textW = frame.subPill.text:GetStringWidth() or 260
        frame.subPill:SetWidth(math.max(240, math.min(420, textW + 24)))
        if Theme and Theme.ApplyPanelStyle then
            local bCol = travelData.subPillBorder or { 0.22, 0.90, 0.50, 0.75 }
            Theme:ApplyPanelStyle(frame.subPill, { 0.05, 0.07, 0.11, 0.92 }, bCol)
        end
        frame.subPill:Show()
    else
        frame.subPill:Hide()
    end
end

function GLF.UI:UpdateTravelHUD(travelData)
    if activeTravelData and hudFrame and hudFrame:IsShown() then
        -- Strict lock: if actively riding on transport or showing arrival banner, never allow platform wait to overwrite it!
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
            hudFrame.destText:SetText(travelData.title)
        end
        ApplySubPill(hudFrame, travelData)
    else
        self:ShowTravelHUD(travelData)
        ApplySubPill(hudFrame, travelData)
    end
end

function GLF.UI:HideTravelHUD(expectedKind)
    if hudFrame then
        if expectedKind and activeTravelData and activeTravelData.kind ~= expectedKind then
            return
        end
        hudFrame:Hide()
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
    })
end

function GLF.UI:HideFlightTimerHUD()
    self:HideTravelHUD("flight")
end
