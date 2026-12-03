-- Guild Ledger: Forever - UI/Widgets/TransitTimetableCard.lua
-- Draggable floating City Timetable Card showing local departures & walk ETAs

local ADDON_NAME, GLF = ...
local TimetableCard = {}
GLF.UI = GLF.UI or {}
GLF.UI.TransitTimetableCard = TimetableCard

local cardFrame = nil
local ticker = nil
local rowPool = {}

local function FormatTime(seconds)
    if GLF and GLF.FormatTime then return GLF:FormatTime(seconds) end
    seconds = math.max(0, math.floor((seconds or 0) + 0.5))
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

function TimetableCard:CreateFrame()
    if cardFrame then return cardFrame end

    cardFrame = CreateFrame("Frame", "GLF_TransitTimetableCard", UIParent, "BackdropTemplate")
    cardFrame:SetSize(280, 160)
    cardFrame:SetPoint("CENTER", UIParent, "CENTER", 200, 50)
    cardFrame:SetMovable(true)
    cardFrame:EnableMouse(true)
    cardFrame:RegisterForDrag("LeftButton")
    cardFrame:SetClampedToScreen(true)
    cardFrame:SetFrameStrata("MEDIUM")
    cardFrame:SetFrameLevel(50)
    cardFrame._glfFrame = true

    local L = GLF.L or {}

    cardFrame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        tile = false,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 }
    })
    cardFrame:SetBackdropColor(0.08, 0.09, 0.12, 0.94)
    cardFrame:SetBackdropBorderColor(0.25, 0.28, 0.35, 0.9)

    cardFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    cardFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, xOfs, yOfs = self:GetPoint()
        if GLF.db and GLF.db.char then
            GLF.db.char.timetableCardPos = { point = point, relPoint = relPoint, x = xOfs, y = yOfs }
        end
    end)

    -- Restore saved position
    if GLF.db and GLF.db.char and GLF.db.char.timetableCardPos then
        local p = GLF.db.char.timetableCardPos
        cardFrame:ClearAllPoints()
        cardFrame:SetPoint(p.point or "CENTER", UIParent, p.relPoint or "CENTER", p.x or 200, p.y or 50)
    end

    -- Header bar
    local header = CreateFrame("Frame", nil, cardFrame)
    header:SetPoint("TOPLEFT", cardFrame, "TOPLEFT", 0, 0)
    header:SetPoint("TOPRIGHT", cardFrame, "TOPRIGHT", 0, 0)
    header:SetHeight(26)

    local title = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", header, "LEFT", 10, 0)
    title:SetText("|cffE5B842" .. (L["TRAVEL_TIMETABLE_TITLE"] or "Timetable & Departures") .. "|r")

    local closeBtn = CreateFrame("Button", nil, header, "UIPanelCloseButton")
    closeBtn:SetSize(22, 22)
    closeBtn:SetPoint("RIGHT", header, "RIGHT", -2, 0)
    closeBtn:SetScript("OnClick", function()
        TimetableCard:Hide()
    end)

    -- Location subtitle
    local subtitle = cardFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    subtitle:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 10, -2)
    subtitle:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", -10, -2)
    subtitle:SetJustifyH("LEFT")
    subtitle:SetWordWrap(false)
    subtitle:SetTextColor(0.65, 0.68, 0.75)
    cardFrame.subtitle = subtitle

    -- Container for transport entries
    local container = CreateFrame("Frame", nil, cardFrame)
    container:SetPoint("TOPLEFT", subtitle, "BOTTOMLEFT", 0, -6)
    container:SetPoint("BOTTOMRIGHT", cardFrame, "BOTTOMRIGHT", -8, 8)
    cardFrame.container = container

    cardFrame:SetScript("OnShow", function()
        TimetableCard:Refresh()
        if not ticker then
            ticker = C_Timer.NewTicker(1.0, function()
                if cardFrame and cardFrame:IsShown() then
                    TimetableCard:Refresh()
                end
            end)
        end
    end)

    cardFrame:SetScript("OnHide", function()
        if ticker then
            ticker:Cancel()
            ticker = nil
        end
    end)

    if GLF.UI and GLF.UI.Theme and GLF.UI.Theme.ApplyFontToHierarchy then
        GLF.UI.Theme:ApplyFontToHierarchy(cardFrame)
    end

    cardFrame:Hide()
    return cardFrame
end

local function GetRow(parent, index)
    if rowPool[index] then
        rowPool[index]:Show()
        return rowPool[index]
    end

    local row = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    row:SetHeight(58)
    row:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 }
    })
    row:SetBackdropColor(0.12, 0.14, 0.18, 0.8)
    row:SetBackdropBorderColor(0.2, 0.22, 0.28, 0.6)

    local distText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    distText:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -6)
    distText:SetJustifyH("RIGHT")
    distText:SetTextColor(0.65, 0.68, 0.75)
    row.distText = distText

    local title = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -6)
    title:SetPoint("RIGHT", distText, "LEFT", -6, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    row.title = title

    local statusBadge = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    statusBadge:SetPoint("TOPRIGHT", distText, "BOTTOMRIGHT", 0, -4)
    statusBadge:SetJustifyH("RIGHT")
    row.statusBadge = statusBadge

    local waitText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    waitText:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    waitText:SetPoint("RIGHT", statusBadge, "LEFT", -6, 0)
    waitText:SetJustifyH("LEFT")
    waitText:SetWordWrap(false)
    row.waitText = waitText

    local walkText = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    walkText:SetPoint("TOPLEFT", waitText, "BOTTOMLEFT", 0, -4)
    walkText:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    walkText:SetJustifyH("LEFT")
    walkText:SetWordWrap(true)
    row.walkText = walkText

    if GLF.UI and GLF.UI.Theme and GLF.UI.Theme.ApplyFontToHierarchy then
        GLF.UI.Theme:ApplyFontToHierarchy(row)
    end

    rowPool[index] = row
    return row
end

function TimetableCard:Refresh()
    if not cardFrame or not cardFrame:IsShown() then return end

    local L = GLF.L or {}
    local zoneName = (GetRealZoneText and GetRealZoneText()) or (GetZoneText and GetZoneText()) or (L["TRAVEL_CURRENT_AREA"] or "Current Area")
    cardFrame.subtitle:SetText(string.format(L["TRAVEL_LOCATION_FMT"] or "Location: |cffffffff%s|r", zoneName))

    local tm = GLF.Modules and GLF.Modules.TransitManager
    local transports = tm and tm:GetLocalCityTransports()

    -- Hide existing rows
    for _, r in pairs(rowPool) do
        r:Hide()
    end

    if not transports or #transports == 0 then
        cardFrame:SetSize(320, 92)
        local emptyRow = GetRow(cardFrame.container, 1)
        emptyRow:SetPoint("TOPLEFT", cardFrame.container, "TOPLEFT", 0, 0)
        emptyRow:SetPoint("TOPRIGHT", cardFrame.container, "TOPRIGHT", 0, 0)
        emptyRow:SetHeight(40)
        emptyRow.title:SetText("|cff888888" .. (L["TRAVEL_NO_LOCAL_DEPARTURES"] or "No departures in this zone.") .. "|r")
        emptyRow.distText:SetText("")
        emptyRow.waitText:SetText("")
        emptyRow.statusBadge:SetText("")
        emptyRow.walkText:SetText("")
        return
    end

    local totalHeight = 46 + (#transports * 62)
    cardFrame:SetSize(380, totalHeight)

    for i, tr in ipairs(transports) do
        local row = GetRow(cardFrame.container, i)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", cardFrame.container, "TOPLEFT", 0, -(i - 1) * 62)
        row:SetPoint("TOPRIGHT", cardFrame.container, "TOPRIGHT", 0, -(i - 1) * 62)
        row:SetHeight(58)

        local kindLabel = (tr.kind == "tram") and (L["TRAVEL_KIND_TRAM"] or "Tram")
            or ((tr.kind == "zeppelin") and (L["TRAVEL_KIND_ZEPPELIN"] or "Zeppelin")
            or ((tr.kind == "airship") and (L["TRAVEL_KIND_AIRSHIP"] or "Airship")
            or (L["TRAVEL_KIND_BOAT"] or "Boat")))
        local track = ""
        if tr.kind == "tram" and tr.bestRouteId then
            track = (tr.bestRouteId == "tram-176080") and (L["TRAVEL_TRACK_1"] or " [Track 1]") or (L["TRAVEL_TRACK_2"] or " [Track 2]")
        end

        if tr.isDirect then
            row.title:SetText(string.format("|cff38D975[%s]|r |cffffffff%s -> |cff71D5FF%s|r%s", L["TRAVEL_LOCAL_TAG"] or "Local", kindLabel, tr.to, track))
            row.distText:SetText(string.format("|cff38D975%d yd|r", tr.distanceYards))
        else
            row.title:SetText(string.format("|cffE5B842[%s]|r |cffffffff%s -> |cff71D5FF%s|r%s", tr.from, kindLabel, tr.to, track))
            row.distText:SetText(string.format("|cffA3A3A3%d yd|r", tr.distanceYards))
        end

        if tr.isTimed and tr.arrSec ~= nil then
            if tr.isBoarding then
                row.waitText:SetText("|cff38D975" .. string.format(L["TRAVEL_BOARDING_FMT"] or "Boarding! Departs in: %s", FormatTime(tr.depSec or 15)) .. "|r")
            else
                row.waitText:SetText("|cffFFCC00" .. string.format(L["TRAVEL_ARRIVES_DEP_FMT"] or "Arrives: %s (Departs: %s)", FormatTime(tr.arrSec), FormatTime(tr.depSec or (tr.arrSec + 60))) .. "|r")
            end
        else
            row.waitText:SetText("|cff888888" .. (L["TRAVEL_SEARCHING_SCHEDULE"] or "Searching timetable...") .. "|r")
        end

        if tr.statusColor == "green" then
            row.statusBadge:SetText(string.format("|cff38D975[%s]|r", tr.statusText))
        elseif tr.statusColor == "yellow" then
            row.statusBadge:SetText(string.format("|cffFF9900[%s]|r", tr.statusText))
        elseif tr.statusColor == "red" then
            row.statusBadge:SetText(string.format("|cffFF4444[%s]|r", tr.statusText))
        else
            row.statusBadge:SetText(string.format("|cff888888[%s]|r", tr.statusText))
        end

        local pctTag = (tr.speedPct and tr.speedPct ~= 100) and string.format(" (%d%%)", tr.speedPct) or ""
        if tr.isDirect then
            if tr.isMounted then
                row.walkText:SetText(string.format(L["TRAVEL_ETA_MOUNTED_FMT"] or "Ride time%s: %s", pctTag, FormatTime(tr.walkSec)))
            else
                row.walkText:SetText(string.format(L["TRAVEL_ETA_WALK_MOUNT_FMT"] or "Walk time%s: %s (Mount: %s)", pctTag, FormatTime(tr.walkSec), FormatTime(tr.mountSec)))
            end
        else
            row.walkText:SetText("|cffFF9900" .. string.format(L["TRAVEL_TRANSFER_ETA_FMT"] or "Transfer at %s dock (Travel%s: %s)", tr.from, pctTag, FormatTime(tr.walkSec)) .. "|r")
        end
    end
end

function TimetableCard:Toggle()
    local frame = self:CreateFrame()
    if frame:IsShown() then
        frame:Hide()
    else
        frame:Show()
    end
end

function TimetableCard:IsShown()
    return cardFrame and cardFrame:IsShown() or false
end

function TimetableCard:Show()
    local frame = self:CreateFrame()
    frame:Show()
    if GLF.Modules and GLF.Modules.OpenMapBridge then
        GLF.Modules.OpenMapBridge:RefreshMenuToggles()
    end
end

function TimetableCard:Hide()
    if cardFrame then
        cardFrame:Hide()
    end
    if GLF.Modules and GLF.Modules.OpenMapBridge then
        GLF.Modules.OpenMapBridge:RefreshMenuToggles()
    end
end
