-- Guild Ledger: Forever - Modules/Travel/FlightTracker.lua
-- Flight Master Taxi Learning Engine, Faction-Aware Dijkstra Estimator & HUD Controller

local ADDON_NAME, GLF = ...
local FlightTracker = {}
GLF.Modules = GLF.Modules or {}
GLF.Modules.FlightTracker = FlightTracker

local FLIGHT_SPEED = 30 -- yards / second along the path
local FLIGHT_HOP_PENALTY = 2 -- seconds take-off / landing per leg
local MIN_FLIGHT, MAX_FLIGHT = 4, 3600
local LAND_VERIFY_RADIUS = 300 -- yards from destination node to accept learned flight time

local activeFlight = nil
local currentTaxiOrigin = nil
local taxiSlots = {}
local adjCache = nil
local nodeByIdCache = nil

-- ============================================================================
-- Database & Initialization
-- ============================================================================
function FlightTracker:EnsureDB()
    if not GLF.db then return {} end
    GLF.db.factionrealm = GLF.db.factionrealm or {}
    GLF.db.factionrealm.flightTimes = GLF.db.factionrealm.flightTimes or {}

    -- Also maintain guild copy for P2P replication
    local gdb = GLF:GetGuildDB()
    if gdb then
        gdb.travel = gdb.travel or {}
        gdb.travel.flightTimes = gdb.travel.flightTimes or {}
    end

    return GLF.db.factionrealm
end

function FlightTracker:Init()
    self:EnsureDB()

    -- Hook Taxi Node Selection
    if hooksecurefunc and TakeTaxiNode then
        hooksecurefunc("TakeTaxiNode", function(slot)
            FlightTracker:OnTakeTaxiNode(slot)
        end)
    end

    -- Monitor Taxi Frame Open / Close to pre-resolve slots & highlight GPS flight destination
    GLF:RegisterGameEvent("TAXIMAP_OPENED", function()
        FlightTracker:OnTaxiMapOpened()
    end)
    GLF:RegisterGameEvent("TAXIMAP_CLOSED", function()
        FlightTracker:HideTaxiHighlight()
    end)

    -- Register SyncEngine handler for peer learned flight times
    if GLF.SyncEngine and GLF.SyncEngine.RegisterHandler then
        GLF.SyncEngine:RegisterHandler("TR_FLIGHT", function(engine, body, channel, sender)
            FlightTracker:OnSyncFlight(body, sender)
        end)
    end

    -- Polling ticker to detect flight takeoff and landing (0.2s for prompt responsiveness)
    if C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(0.25, function()
            FlightTracker:CheckFlightState()
        end)
    end
end

-- ============================================================================
-- Taxi Interaction & State Tracking
-- ============================================================================
local function GetCharFlightKey()
    local name = (UnitName and UnitName("player")) or "Player"
    local realm = (GetRealmName and GetRealmName()) or "Realm"
    return name .. "-" .. realm
end

local function GetCharKnownTaxiMap(create)
    if not GLF.db then return nil end
    if create then
        GLF.db.knownTaxiNodes = GLF.db.knownTaxiNodes or {}
        local key = GetCharFlightKey()
        GLF.db.knownTaxiNodes[key] = GLF.db.knownTaxiNodes[key] or {}
        return GLF.db.knownTaxiNodes[key]
    else
        if not GLF.db.knownTaxiNodes then return nil end
        return GLF.db.knownTaxiNodes[GetCharFlightKey()]
    end
end

function FlightTracker:OnTaxiMapOpened()
    for k in pairs(taxiSlots) do taxiSlots[k] = nil end
    currentTaxiOrigin = nil

    -- 1. Modern C_TaxiMap query (Interface 16001 / Camelot Engine)
    local mapID = GetTaxiMapID and GetTaxiMapID()
    if mapID and C_TaxiMap and C_TaxiMap.GetAllTaxiNodes then
        local ok, list = pcall(C_TaxiMap.GetAllTaxiNodes, mapID)
        if ok and type(list) == "table" then
            for i = 1, #list do
                local info = list[i]
                if type(info) == "table" and info.slotIndex then
                    taxiSlots[info.slotIndex] = {
                        id = info.nodeID,
                        name = info.name,
                    }
                end
            end
        end
    end

    local knownMap = GetCharKnownTaxiMap(true)

    -- 2. Scan slot metadata and identify CURRENT node
    local num = (NumTaxiNodes and NumTaxiNodes()) or 0
    for i = 1, num do
        local nodeType = TaxiNodeGetType and TaxiNodeGetType(i)
        local name = TaxiNodeName and TaxiNodeName(i)
        local x, y = nil, nil
        if TaxiNodePosition then x, y = TaxiNodePosition(i) end

        local existingId = taxiSlots[i] and taxiSlots[i].id
        local nodeId = existingId or self:FindNodeIdByName(name)

        taxiSlots[i] = {
            id = nodeId,
            name = name or (taxiSlots[i] and taxiSlots[i].name) or "Unknown",
            x = x,
            y = y,
            type = nodeType,
        }

        if nodeId and (nodeType == "CURRENT" or nodeType == "REACHABLE") and knownMap then
            knownMap[nodeId] = true
        end

        if nodeType == "CURRENT" then
            currentTaxiOrigin = taxiSlots[i]
        end
    end

    -- Highlight the GPS-planned flight destination node on TaxiFrame
    if C_Timer and C_Timer.After then
        C_Timer.After(0.05, function()
            self:UpdateTaxiHighlight()
        end)
    else
        self:UpdateTaxiHighlight()
    end
end

local taxiHighlightFrame = nil

function FlightTracker:HideTaxiHighlight()
    if taxiHighlightFrame then
        taxiHighlightFrame:Hide()
    end
end

function FlightTracker:UpdateTaxiHighlight()
    if (GLF.db and GLF.db.settings and GLF.db.settings.navTaxiHighlight == false) or not TaxiFrame or not TaxiFrame:IsShown() then
        self:HideTaxiHighlight()
        return
    end

    local router = GLF.Modules and GLF.Modules.MultimodalRouter
    if not router or not router.GetPendingFlightTarget then
        self:HideTaxiHighlight()
        return
    end

    local targetNodeId, targetNodeName = router:GetPendingFlightTarget()
    if not targetNodeId and not targetNodeName then
        self:HideTaxiHighlight()
        return
    end

    local targetSlot = nil
    local lowerTarget = targetNodeName and string.lower(targetNodeName)
    local shortTarget = lowerTarget and string.match(lowerTarget, "^([^,]+)")

    for slotIdx, info in pairs(taxiSlots) do
        if info.type == "REACHABLE" then
            if targetNodeId and info.id == targetNodeId then
                targetSlot = slotIdx
                break
            elseif lowerTarget and info.name then
                local lName = string.lower(info.name)
                if lName == lowerTarget or (shortTarget and string.find(lName, shortTarget, 1, true)) then
                    targetSlot = slotIdx
                    break
                end
            end
        end
    end

    if not targetSlot then
        self:HideTaxiHighlight()
        return
    end

    local btn = _G["TaxiButton" .. targetSlot]
    if not btn or not btn:IsShown() then
        self:HideTaxiHighlight()
        return
    end

    if not taxiHighlightFrame then
        local f = CreateFrame("Frame", "GLF_TaxiTargetHighlight", TaxiFrame)
        f:SetSize(44, 44)
        f:EnableMouse(false)
        f._glfFrame = true

        local glow = f:CreateTexture(nil, "BACKGROUND")
        glow:SetTexture("Interface\\AddOns\\GuildLedgerForever\\Media\\Nav\\glow")
        glow:SetSize(56, 56)
        glow:SetPoint("CENTER")
        glow:SetBlendMode("ADD")
        glow:SetVertexColor(0.2, 1.0, 0.45, 0.75)
        f.glow = glow

        local ring = f:CreateTexture(nil, "OVERLAY")
        ring:SetTexture("Interface\\AddOns\\GuildLedgerForever\\Media\\Nav\\arrived")
        ring:SetSize(38, 38)
        ring:SetPoint("CENTER")
        ring:SetVertexColor(0.22, 1.0, 0.45, 1.0)
        f.ring = ring

        local badge = CreateFrame("Frame", nil, f, "BackdropTemplate")
        badge:SetPoint("BOTTOM", f, "TOP", 0, 2)
        badge:SetHeight(18)
        badge:EnableMouse(false)
        badge:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = 1,
        })
        badge:SetBackdropColor(0.06, 0.10, 0.08, 0.94)
        badge:SetBackdropBorderColor(0.22, 0.90, 0.45, 1.0)
        f.badge = badge

        local lbl = badge:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        lbl:SetPoint("CENTER", badge, "CENTER", 0, 0)
        if GLF.UI and GLF.UI.Theme and GLF.UI.Theme.ApplyFont then
            GLF.UI.Theme:ApplyFont(lbl)
        end
        f.lbl = lbl

        -- Smooth pulsing animation
        f.elapsed = 0
        f:SetScript("OnUpdate", function(selfF, dt)
            selfF.elapsed = (selfF.elapsed or 0) + dt
            local pulse = 0.5 + 0.5 * math.sin(selfF.elapsed * 5.0)
            local s = 34 + pulse * 10
            selfF.ring:SetSize(s, s)
            selfF.glow:SetAlpha(0.45 + pulse * 0.45)
        end)

        taxiHighlightFrame = f
    end

    taxiHighlightFrame:SetParent(TaxiFrame)
    taxiHighlightFrame:SetFrameStrata(btn:GetFrameStrata() or "HIGH")
    taxiHighlightFrame:SetFrameLevel((btn:GetFrameLevel() or 10) + 10)
    taxiHighlightFrame:ClearAllPoints()
    taxiHighlightFrame:SetPoint("CENTER", btn, "CENTER", 0, 0)

    local shortLabel = (taxiSlots[targetSlot] and taxiSlots[targetSlot].name) or targetNodeName or "GPS"
    shortLabel = string.match(shortLabel, "^([^,]+)") or shortLabel
    taxiHighlightFrame.lbl:SetText("|cff38D975GPS:|r |cffFFFFFF" .. shortLabel .. "|r")
    local w = math.max(64, (taxiHighlightFrame.lbl:GetStringWidth() or 60) + 14)
    taxiHighlightFrame.badge:SetWidth(w)
    taxiHighlightFrame:Show()
end

function FlightTracker:IsFlightKnown(nodeId)
    if not nodeId then return false end
    local knownMap = GetCharKnownTaxiMap(false)
    if knownMap and knownMap[nodeId] then
        return true
    end
    if _G.Polestar and _G.Polestar.Nav and _G.Polestar.Nav.GetKnownTaxiNodes then
        local pKnown = _G.Polestar.Nav.GetKnownTaxiNodes()
        if pKnown and pKnown[nodeId] then
            return true
        end
    end
    -- Fallback: if player has not yet opened any taxi map on this character, return true to avoid blanking
    if not knownMap or not next(knownMap) then
        return true
    end
    return false
end

function FlightTracker:OnTakeTaxiNode(slot)
    if not slot then return end
    local dest = taxiSlots[slot]
    local destName = (dest and dest.name) or (TaxiNodeName and TaxiNodeName(slot)) or "Destination"
    local destId = (dest and dest.id) or self:FindNodeIdByName(destName)
    local fromId = currentTaxiOrigin and currentTaxiOrigin.id
    local fromName = currentTaxiOrigin and currentTaxiOrigin.name or "Origin"

    -- 1. Try TravelBridge first (checks Polestar if active, else falls back to GLF)
    local totalSec, source = nil, nil
    local TB = GLF.Modules and GLF.Modules.TravelBridge
    if TB and TB.GetFlightDuration then
        totalSec, source = TB:GetFlightDuration(fromId, destId, fromName, destName)
    end
    if not totalSec or totalSec <= 0 then
        totalSec, source = self:GetFlightDuration(fromId, destId, fromName, destName)
    end

    activeFlight = {
        fromId = fromId,
        toId = destId,
        fromName = fromName,
        toName = destName,
        totalDuration = totalSec or 120,
        isEstimate = (source == "estimate"),
        startTime = nil,
        isAirborne = false,
    }
end

function FlightTracker:CheckFlightState()
    local C = GLF.Compat
    local onTaxi = (C and C.IsOnTaxi and C.IsOnTaxi()) or (UnitOnTaxi and UnitOnTaxi("player"))
    local db = self:EnsureDB()

    if onTaxi then
        if activeFlight and not activeFlight.isAirborne then
            -- Take-off detected!
            activeFlight.isAirborne = true
            activeFlight.startTime = GetTime()

            -- Persist active flight to SavedVariables across /reload or disconnect
            if db then
                db.activeFlightState = {
                    fromId = activeFlight.fromId,
                    toId = activeFlight.toId,
                    fromName = activeFlight.fromName,
                    toName = activeFlight.toName,
                    totalDuration = activeFlight.totalDuration,
                    isEstimate = activeFlight.isEstimate,
                    serverStart = GetServerTime(),
                }
            end

            -- Broadcast flight status to guild peers (TR_STATE)
            if GLF.SyncEngine and GLF.SyncEngine.QueueMessage then
                local payload = string.format("TAXI:%s:%d:%d", activeFlight.toName or "Destination", math.floor(activeFlight.totalDuration or 120), GetServerTime())
                GLF.SyncEngine:QueueMessage("TR_STATE", payload, "GUILD")
            end

            -- Open Floating HUD Timer Bar
            if GLF.UI and GLF.UI.ShowFlightTimerHUD then
                GLF.UI:ShowFlightTimerHUD(activeFlight)
            end
        elseif not activeFlight then
            -- Re-attached to a flight already in progress upon reload or relog
            local saved = db and db.activeFlightState
            local resumed = false
            if saved and type(saved.serverStart) == "number" then
                local now = GetServerTime()
                local elapsed = math.max(0, now - saved.serverStart)
                if elapsed < (saved.totalDuration or 3600) then
                    activeFlight = {
                        fromId = saved.fromId,
                        toId = saved.toId,
                        fromName = saved.fromName,
                        toName = saved.toName,
                        totalDuration = saved.totalDuration,
                        isEstimate = saved.isEstimate,
                        startTime = GetTime() - elapsed,
                        isAirborne = true,
                    }
                    resumed = true
                end
            end

            if not resumed then
                local totalSec = 120
                activeFlight = {
                    fromName = "Flight",
                    toName = "Destination",
                    totalDuration = totalSec,
                    isEstimate = true,
                    startTime = GetTime() - 10,
                    isAirborne = true,
                }
            end

            if GLF.UI and GLF.UI.ShowFlightTimerHUD then
                GLF.UI:ShowFlightTimerHUD(activeFlight)
            end
        end
    else
        if activeFlight and activeFlight.isAirborne then
            -- Landing detected!
            local elapsed = GetTime() - (activeFlight.startTime or GetTime())
            if elapsed >= MIN_FLIGHT and elapsed <= MAX_FLIGHT then
                -- Verify player actually reached near destination before saving
                if self:IsNearDestination(activeFlight.toId) then
                    self:RecordLearnedFlight(activeFlight.fromId, activeFlight.toId, activeFlight.fromName, activeFlight.toName, elapsed, true)
                end
            end

            -- Clear active flight persistence
            if db then
                db.activeFlightState = nil
            end

            -- Broadcast landing to guild peers (TR_STATE)
            if GLF.SyncEngine and GLF.SyncEngine.QueueMessage then
                GLF.SyncEngine:QueueMessage("TR_STATE", "LAND", "GUILD")
            end

            -- Show arrival feedback and automatically fade out
            if GLF.UI and GLF.UI.ShowTravelHUD then
                GLF.UI:ShowTravelHUD({
                    kind = "flight",
                    title = string.format("Repülés: Megérkezés - %s!", activeFlight.toName or "Célállomás"),
                    remainingSec = 0,
                    totalDuration = activeFlight.totalDuration or 120,
                    progress = 1.0,
                    isRiding = false,
                    isArrived = true,
                })
            elseif GLF.UI and GLF.UI.HideFlightTimerHUD then
                GLF.UI:HideFlightTimerHUD()
            end
            activeFlight = nil
        end
    end
end

-- ============================================================================
-- Destination Proximity Verification
-- ============================================================================
function FlightTracker:IsNearDestination(destNodeId)
    if not destNodeId then return true end
    local node = self:GetNodeById(destNodeId)
    if not node then return true end

    local destContinent = node[2]
    local destWx = node[3]
    local destWy = node[4]
    if not destWx or not destWy then return true end

    local TB = GLF.Modules and GLF.Modules.TravelBridge
    if TB and TB.GetPlayerWorldPosition then
        local pContinent, pWx, pWy = TB:GetPlayerWorldPosition()
        if pContinent and pWx and pWy then
            if pContinent ~= destContinent then return false end
            local dx = pWx - destWx
            local dy = pWy - destWy
            local dist = math.sqrt(dx * dx + dy * dy)
            return dist <= LAND_VERIFY_RADIUS
        end
    end
    return true
end

-- ============================================================================
-- Duration Calculations & Faction-Aware Dijkstra Path Estimator
-- ============================================================================
function FlightTracker:MakeFlightKey(fromId, toId, fromName, toName)
    if fromId and toId then
        return tostring(fromId) .. ">" .. tostring(toId)
    elseif fromName and toName then
        return string.lower(strtrim(fromName)) .. ">" .. string.lower(strtrim(toName))
    end
    return nil
end

function FlightTracker:GetFlightDuration(fromId, toId, fromName, toName)
    local db = self:EnsureDB()
    local key = self:MakeFlightKey(fromId, toId, fromName, toName)

    -- 1. Check local learned flight times
    if key and db and db.flightTimes and db.flightTimes[key] then
        return db.flightTimes[key], "learned"
    end

    -- 2. Fallback check in Guild DB copy
    local gdb = GLF:GetGuildDB()
    if key and gdb and gdb.travel and gdb.travel.flightTimes and gdb.travel.flightTimes[key] then
        return gdb.travel.flightTimes[key], "learned"
    end

    -- 3. Faction-aware Dijkstra estimation over flight legs
    if fromId and toId and fromId ~= toId then
        local est = self:EstimateFlightDijkstra(fromId, toId)
        if est and est > 0 then
            return est, "estimate"
        end
    end

    return 90, "estimate"
end

function FlightTracker:RecordLearnedFlight(fromId, toId, fromName, toName, seconds, broadcast)
    local db = self:EnsureDB()
    local key = self:MakeFlightKey(fromId, toId, fromName, toName)
    if not key then return false end

    local rounded = math.floor(seconds + 0.5)
    if db and db.flightTimes then
        db.flightTimes[key] = rounded
    end

    local gdb = GLF:GetGuildDB()
    if gdb and gdb.travel and gdb.travel.flightTimes then
        gdb.travel.flightTimes[key] = rounded
    end

    if broadcast and GLF.SyncEngine and GLF.SyncEngine.QueueMessage then
        local payload = string.format("%s:%d", key, rounded)
        GLF.SyncEngine:QueueMessage("TR_FLIGHT", payload, "GUILD")
    end
    return true
end

function FlightTracker:OnSyncFlight(payload, sender)
    if not payload or sender == GLF:GetPlayerShortName() then return end
    local key, secStr = string.match(payload, "^([^:]+):(%d+)$")
    if key and secStr then
        local secs = tonumber(secStr)
        if secs and secs >= MIN_FLIGHT and secs <= MAX_FLIGHT then
            local db = self:EnsureDB()
            if db and db.flightTimes and not db.flightTimes[key] then
                db.flightTimes[key] = secs
            end
        end
    end
end

function FlightTracker:GetNodeById(nodeId)
    if not nodeByIdCache then
        nodeByIdCache = {}
        local nodes = GLF.Data and GLF.Data.TaxiNodes
        if nodes then
            for _, n in ipairs(nodes) do
                if n[1] then nodeByIdCache[n[1]] = n end
            end
        end
    end
    return nodeByIdCache[nodeId]
end

function FlightTracker:BuildAdjacencyGraph()
    if adjCache then return adjCache end
    local flights = GLF.Data and GLF.Data.Flights
    if not flights then return {} end

    adjCache = {}
    for i = 1, #flights - 2, 3 do
        local u = flights[i]
        local v = flights[i + 1]
        local yards = flights[i + 2]
        if u and v and yards then
            adjCache[u] = adjCache[u] or {}
            table.insert(adjCache[u], { node = v, yards = yards })
        end
    end
    return adjCache
end

function FlightTracker:EstimateFlightDijkstra(fromId, toId)
    local flights = GLF.Data and GLF.Data.Flights
    if not flights or fromId == toId then return nil end

    -- Flight path discovery check: destination must be known by the player character
    if not self:IsFlightKnown(toId) then
        return nil
    end

    local adj = self:BuildAdjacencyGraph()
    local myFaction = (UnitFactionGroup and UnitFactionGroup("player") == "Horde") and 2 or 1

    local dist = { [fromId] = 0 }
    local done = {}

    while true do
        local u, best = nil, math.huge
        for id, dv in pairs(dist) do
            if not done[id] and dv < best then
                u, best = id, dv
            end
        end

        if not u then break end
        if u == toId then
            return math.floor(best + 0.5)
        end

        done[u] = true
        local neighbors = adj[u] or {}
        for _, edge in ipairs(neighbors) do
            local v = edge.node
            if not done[v] then
                -- Intermediate nodes must also be known by character
                local vKnown = (v == toId) or self:IsFlightKnown(v)
                if vKnown then
                    -- Faction check: do not route through enemy flight nodes
                    local vNode = self:GetNodeById(v)
                    local vFaction = vNode and vNode[8] or 3
                    if vFaction == 3 or vFaction == myFaction or v == toId then
                        local legSec = (edge.yards / FLIGHT_SPEED) + FLIGHT_HOP_PENALTY
                        local alt = best + legSec
                        if not dist[v] or alt < dist[v] then
                            dist[v] = alt
                        end
                    end
                end
            end
        end
    end
    return nil
end

function FlightTracker:FindNodeIdByName(nodeName)
    if not nodeName or nodeName == "" then return nil end
    local nodes = GLF.Data and GLF.Data.TaxiNodes
    if not nodes then return nil end

    local clean = string.lower(strtrim(nodeName))

    -- 1. Exact full name match (e.g. "Stormwind, Elwynn")
    for _, node in ipairs(nodes) do
        local nName = node[9]
        if nName and string.lower(strtrim(nName)) == clean then
            return node[1]
        end
    end

    -- 2. Short name match before comma (e.g. "Stormwind" -> "Stormwind, Elwynn")
    local cleanShort = clean:match("^([^,]+)")
    if cleanShort then
        cleanShort = strtrim(cleanShort)
        for _, node in ipairs(nodes) do
            local nName = node[9]
            if nName then
                local nShort = string.lower(nName):match("^([^,]+)")
                if nShort and strtrim(nShort) == cleanShort then
                    return node[1]
                end
            end
        end
    end

    -- 3. Case-insensitive substring match
    for _, node in ipairs(nodes) do
        local nName = node[9]
        if nName then
            local nLower = string.lower(nName)
            if string.find(nLower, clean, 1, true) or string.find(clean, nLower, 1, true) then
                return node[1]
            end
        end
    end

    return nil
end

function FlightTracker:GetActiveFlight()
    return activeFlight
end
