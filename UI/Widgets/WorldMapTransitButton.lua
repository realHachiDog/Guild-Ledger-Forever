-- Guild Ledger: Forever - UI/Widgets/WorldMapTransitButton.lua
-- Circular gold-bordered World Map button docked below GatherLite
-- Displays local city departures, walk ETA & status tooltip, pins Timetable Card

local ADDON_NAME, GLF = ...
local TransitButton = {}
GLF.UI = GLF.UI or {}
GLF.UI.WorldMapTransitButton = TransitButton

local button = nil
local partyRouteBtn = nil
local lastAnchor = nil
local updateElapsed = 0

local function FormatTime(seconds)
    if GLF and GLF.FormatTime then return GLF:FormatTime(seconds) end
    seconds = math.max(0, math.floor((seconds or 0) + 0.5))
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

local function PlaceButton()
    if not button or not WorldMapFrame then return end

    local viewport = WorldMapFrame.ScrollContainer or WorldMapFrame

    -- Priority 1: Align directly underneath GatherLiteWorldmapButton if it exists
    local gatherLiteBtn = _G.GatherLiteWorldmapButton
    if gatherLiteBtn and gatherLiteBtn:IsShown() then
        if lastAnchor ~= gatherLiteBtn then
            lastAnchor = gatherLiteBtn
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", gatherLiteBtn, "BOTTOMLEFT", 0, -2)
        end
        return
    end

    -- Priority 2: Standalone placement at top-left of WorldMap viewport
    if lastAnchor ~= viewport then
        lastAnchor = viewport
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", viewport, "TOPLEFT", 3, -66)
    end
end

function TransitButton:UpdateTooltip()
    if not GameTooltip:IsOwned(button) then return end

    local L = GLF.L or {}
    GameTooltip:ClearLines()
    GameTooltip:AddLine(L["TRAVEL_TT_HEADER"] or "|cffE5B842Guild Ledger|r: Timetable & Travel", 1, 1, 1)

    local zoneName = (GetRealZoneText and GetRealZoneText()) or (GetZoneText and GetZoneText()) or (L["TRAVEL_CURRENT_AREA"] or "Current Area")
    GameTooltip:AddLine(string.format(L["TRAVEL_TT_LOCATION_FMT"] or "|cffA3A3A3Location: %s|r", zoneName), 0.8, 0.8, 0.8)
    GameTooltip:AddLine(" ")

    local tm = GLF.Modules and GLF.Modules.TransitManager
    local transports = tm and tm:GetLocalCityTransports()

    if not transports or #transports == 0 then
        GameTooltip:AddLine("|cff888888" .. (L["TRAVEL_TT_NO_DIRECT_1"] or "No direct boat, zeppelin") .. "|r", 0.7, 0.7, 0.7)
        GameTooltip:AddLine("|cff888888" .. (L["TRAVEL_TT_NO_DIRECT_2"] or "or tram departures in this zone.") .. "|r", 0.7, 0.7, 0.7)
    else
        local shownDirectHeader = false
        local shownTransferHeader = false

        for _, tr in ipairs(transports) do
            local kindLabel = (tr.kind == "tram") and (L["TRAVEL_KIND_TRAM"] or "Tram")
                or ((tr.kind == "zeppelin") and (L["TRAVEL_KIND_ZEPPELIN"] or "Zeppelin")
                or ((tr.kind == "airship") and (L["TRAVEL_KIND_AIRSHIP"] or "Airship")
                or (L["TRAVEL_KIND_BOAT"] or "Boat")))
            local track = ""
            if tr.kind == "tram" and tr.bestRouteId then
                track = (tr.bestRouteId == "tram-176080") and (L["TRAVEL_TRACK_1"] or " [Track 1]") or (L["TRAVEL_TRACK_2"] or " [Track 2]")
            end

            if tr.isDirect then
                if not shownDirectHeader then
                    shownDirectHeader = true
                    GameTooltip:AddLine("|cff38D975" .. (L["TRAVEL_TT_DIRECT_HEADER"] or "Direct local departures (from here):") .. "|r", 0.2, 0.9, 0.4)
                end
                GameTooltip:AddDoubleLine(
                    string.format("  |cff38D975●|r |cffFFFFFF%s -> |cff71D5FF%s|r%s", kindLabel, tr.to, track),
                    "|cff38D975" .. string.format(L["TRAVEL_TT_LOCAL_DOCK_FMT"] or "%d yd (Local dock)", tr.distanceYards) .. "|r"
                )
            else
                if not shownTransferHeader then
                    shownTransferHeader = true
                    if shownDirectHeader then GameTooltip:AddLine(" ") end
                    GameTooltip:AddLine("|cffE5B842" .. (L["TRAVEL_TT_TRANSFER_HEADER"] or "Nearby transfer routes (not from here!):") .. "|r", 1.0, 0.8, 0.2)
                end
                GameTooltip:AddDoubleLine(
                    string.format("  |cffE5B842[%s]|r |cffFFFFFF%s -> |cff71D5FF%s|r%s", tr.from, kindLabel, tr.to, track),
                    string.format("|cffA3A3A3%d yd|r", tr.distanceYards)
                )
            end

            -- Departure time & walk time
            local timeText = ""
            if tr.isTimed and tr.arrSec ~= nil then
                if tr.isBoarding then
                    timeText = "|cff38D975" .. string.format(L["TRAVEL_BOARDING_FMT"] or "Boarding! Departs in: %s", FormatTime(tr.depSec or 15)) .. "|r"
                else
                    timeText = "|cffFFCC00" .. string.format(L["TRAVEL_ARRIVES_DEP_FMT"] or "Arrives: %s (Departs: %s)", FormatTime(tr.arrSec), FormatTime(tr.depSec or (tr.arrSec + 60))) .. "|r"
                end
            else
                timeText = "|cff888888" .. (L["TRAVEL_SEARCHING_SCHEDULE"] or "Searching timetable...") .. "|r"
            end

            local statusBadge = ""
            if tr.statusColor == "green" then
                statusBadge = string.format(" |cff38D975[%s]|r", tr.statusText)
            elseif tr.statusColor == "yellow" then
                statusBadge = string.format(" |cffFF9900[%s]|r", tr.statusText)
            elseif tr.statusColor == "red" then
                statusBadge = string.format(" |cffFF4444[%s]|r", tr.statusText)
            else
                statusBadge = string.format(" |cff888888[%s]|r", tr.statusText)
            end

            local walkNote = tr.isDirect
                and ("|cffA3A3A3" .. string.format(L["TRAVEL_TT_WALK_DOCK_FMT"] or "Walk to dock: %s", FormatTime(tr.walkSec)) .. "|r")
                or ("|cffFF9900" .. string.format(L["TRAVEL_TT_TRANSFER_FIRST_FMT"] or "Travel to %s first (Walk: %s)", tr.from, FormatTime(tr.walkSec)) .. "|r")

            GameTooltip:AddDoubleLine(
                "    " .. timeText .. statusBadge,
                walkNote
            )
            GameTooltip:AddLine(" ")
        end
    end

    GameTooltip:AddLine(L["TRAVEL_TT_LEFT_CLICK"] or "|cff38D975Left-Click:|r Open / pin Timetable Card", 0.6, 0.8, 1)
    GameTooltip:AddLine(L["TRAVEL_TT_SHIFT_CLICK"] or "|cff38D975Shift + Left-Click:|r Route to your map pin (GPS)", 0.6, 0.8, 1)
    GameTooltip:AddLine(L["TRAVEL_TT_RIGHT_CLICK"] or "|cff38D975Right-Click:|r Request timetable sync from guild", 0.6, 0.8, 1)
    GameTooltip:Show()
end

function TransitButton:CreateButton()
    if button or not WorldMapFrame then return end

    local viewport = WorldMapFrame.ScrollContainer or WorldMapFrame
    button = CreateFrame("Button", nil, nil)
    button:SetParent(WorldMapFrame)
    button._glfFrame = true
    button:SetFrameStrata("HIGH")
    button:SetSize(32, 32)
    button:SetFrameLevel(math.min(viewport:GetFrameLevel() + 9005, 9205))
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:SetHighlightTexture(136477) -- "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight"

    -- Border overlay (GatherLite / Minimap circular gold border)
    local overlay = button:CreateTexture(nil, "OVERLAY")
    overlay:SetSize(53, 53)
    overlay:SetTexture(136430) -- "Interface\\Minimap\\MiniMap-TrackingBorder"
    overlay:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)

    -- Background disc
    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetSize(20, 20)
    background:SetTexture(136467) -- "Interface\\Minimap\\UI-Minimap-Background"
    background:SetPoint("TOPLEFT", button, "TOPLEFT", 7, -5)

    -- Original Crisp Circular Compass Icon (replaces broken black inv_misc_compass_01)
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetTexture("Interface\\AddOns\\GuildLedgerForever\\Media\\Nav\\icon-compass")
    icon:SetPoint("CENTER", button, "CENTER", 0, 1)

    PlaceButton()

    -- Repositioning ticker to track GatherLite or OpenMap dynamic changes
    button:SetScript("OnUpdate", function(_, delta)
        updateElapsed = updateElapsed + delta
        if updateElapsed >= 0.25 and not InCombatLockdown() then
            updateElapsed = 0
            PlaceButton()
            if GameTooltip:IsOwned(button) then
                TransitButton:UpdateTooltip()
            end
        end
    end)

    button:SetScript("OnEnter", function()
        GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
        TransitButton:UpdateTooltip()
    end)

    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    button:SetScript("OnClick", function(_, btn)
        if IsShiftKeyDown() then
            local router = GLF.Modules and GLF.Modules.MultimodalRouter
            if router and router.RouteToUserWaypoint then
                router:RouteToUserWaypoint()
            end
            return
        end

        if btn == "LeftButton" then
            if GLF.UI and GLF.UI.TransitTimetableCard then
                GLF.UI.TransitTimetableCard:Toggle()
            end
        elseif btn == "RightButton" then
            -- Force broadcast request to guild
            local L = GLF.L or {}
            local tm = GLF.Modules and GLF.Modules.TransitManager
            local transports = tm and tm:GetLocalCityTransports()
            if transports and #transports > 0 then
                for _, tr in ipairs(transports) do
                    tm:RequestTransitSighting(tr.id)
                end
                GLF:Print("|cff38D975[Travel]|r " .. (L["TRAVEL_SYNC_REQUESTING"] or "Requesting timetable data from guild members..."))
            else
                GLF:Print("|cffE5B842[Travel]|r " .. (L["TRAVEL_NO_LOCAL_ROUTE"] or "No local transit routes in the current zone."))
            end
        end
    end)

    -- Create Party Routes Toggle Button docked directly underneath the Transit Button
    self:CreatePartyRouteButton()
    self:ApplyVisibility()
end

local function IsPartyRoutesEnabled()
    if GLF and GLF.db and GLF.db.showPartyRoutes == false then
        return false
    end
    return true
end

function TransitButton:ApplyVisibility()
    local show = not (GLF.db and GLF.db.settings and GLF.db.settings.showWorldMapTransitBtns == false)
    if button then
        if show then button:Show() else button:Hide() end
    end
    if partyRouteBtn then
        if show then partyRouteBtn:Show() else partyRouteBtn:Hide() end
    end
end

function TransitButton:UpdatePartyRouteButtonVisual()
    if not partyRouteBtn or not partyRouteBtn.icon then return end
    if IsPartyRoutesEnabled() then
        partyRouteBtn.icon:SetVertexColor(0.22, 0.92, 0.65, 1.0)
        partyRouteBtn:SetAlpha(1.0)
    else
        partyRouteBtn.icon:SetVertexColor(0.50, 0.54, 0.60, 0.75)
        partyRouteBtn:SetAlpha(0.72)
    end
end

function TransitButton:CreatePartyRouteButton()
    if partyRouteBtn or not button or not WorldMapFrame then return end

    partyRouteBtn = CreateFrame("Button", nil, nil)
    partyRouteBtn:SetParent(WorldMapFrame)
    partyRouteBtn._glfFrame = true
    partyRouteBtn:SetFrameStrata("HIGH")
    partyRouteBtn:SetSize(32, 32)
    partyRouteBtn:SetFrameLevel(button:GetFrameLevel())
    partyRouteBtn:SetPoint("TOPLEFT", button, "BOTTOMLEFT", 0, -2)
    partyRouteBtn:RegisterForClicks("LeftButtonUp")
    partyRouteBtn:SetHighlightTexture(136477)

    local overlay = partyRouteBtn:CreateTexture(nil, "OVERLAY")
    overlay:SetSize(53, 53)
    overlay:SetTexture(136430)
    overlay:SetPoint("TOPLEFT", partyRouteBtn, "TOPLEFT", 0, 0)

    local background = partyRouteBtn:CreateTexture(nil, "BACKGROUND")
    background:SetSize(20, 20)
    background:SetTexture(136467)
    background:SetPoint("TOPLEFT", partyRouteBtn, "TOPLEFT", 7, -5)

    local icon = partyRouteBtn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetTexture("Interface\\AddOns\\GuildLedgerForever\\Media\\Nav\\icon-party-routes")
    icon:SetPoint("CENTER", partyRouteBtn, "CENTER", 0, 1)
    partyRouteBtn.icon = icon

    self:UpdatePartyRouteButtonVisual()

    partyRouteBtn:SetScript("OnEnter", function(selfBtn)
        local L = GLF.L or {}
        local enabled = IsPartyRoutesEnabled()
        GameTooltip:SetOwner(selfBtn, "ANCHOR_RIGHT")
        GameTooltip:ClearLines()
        GameTooltip:AddLine(L["TRAVEL_PARTY_ROUTES_TITLE"] or "|cffE5B842Guild Ledger|r: Party Routes", 1, 1, 1)
        GameTooltip:AddLine(
            enabled and ("|cff38D975" .. (L["TRAVEL_PARTY_ROUTES_ON"] or "Enabled — showing party members' routes in class colors") .. "|r")
                    or ("|cffA3A3A3" .. (L["TRAVEL_PARTY_ROUTES_OFF"] or "Disabled — click to show party routes on map") .. "|r"),
            0.85, 0.85, 0.85, true
        )
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["TRAVEL_PARTY_ROUTES_CLICK"] or "|cff38D975Left-Click:|r Toggle party routes on World Map", 0.6, 0.8, 1)
        GameTooltip:Show()
    end)

    partyRouteBtn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    partyRouteBtn:SetScript("OnClick", function()
        local newState = not IsPartyRoutesEnabled()
        if GLF and GLF.db then
            GLF.db.showPartyRoutes = newState
        end
        TransitButton:UpdatePartyRouteButtonVisual()
        if GLF.UI and GLF.UI.RoutePainter then
            if not newState and GLF.UI.RoutePainter.ClearFocusedMemberRoute then
                GLF.UI.RoutePainter:ClearFocusedMemberRoute()
            end
            if GLF.UI.RoutePainter.RefreshPartyRoutes then
                GLF.UI.RoutePainter:RefreshPartyRoutes(true)
            end
            GLF.UI.RoutePainter.needsRedraw = true
            GLF.UI.RoutePainter:RedrawWorldMap()
        end
        if GameTooltip:IsOwned(partyRouteBtn) then
            partyRouteBtn:GetScript("OnEnter")(partyRouteBtn)
        end
    end)
end

-- Initialize on load or entering world
local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
initFrame:RegisterEvent("ADDON_LOADED")
initFrame:SetScript("OnEvent", function(self, event, arg1)
    if event == "PLAYER_ENTERING_WORLD" or (event == "ADDON_LOADED" and arg1 == "GatherLite") then
        if WorldMapFrame then
            TransitButton:CreateButton()
        end
    end
end)
