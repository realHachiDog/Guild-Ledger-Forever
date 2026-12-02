-- Guild Ledger: Forever - Modules/Travel/TravelBridge.lua
-- Unified Travel & Transit API Bridge (Polestar hook + Standalone Fallback)

local ADDON_NAME, GLF = ...
local TravelBridge = {}
GLF.Modules = GLF.Modules or {}
GLF.Modules.TravelBridge = TravelBridge

function TravelBridge:IsPolestarAvailable()
    local P = _G.Polestar
    if P and type(P) == "table" and P.Transit and P.Maps then
        return true, P
    end
    return false, nil
end

-- ============================================================================
-- World Position & Distance Helper
-- ============================================================================

local scratchVec = nil
local function GetScratchVector(x, y)
    if not scratchVec then
        scratchVec = (CreateVector2D and CreateVector2D(0, 0)) or { x = 0, y = 0 }
    end
    scratchVec.x = x
    scratchVec.y = y
    return scratchVec
end

-- Returns continentID (0 = EK, 1 = Kalimdor), wx (yards), wy (yards)
function TravelBridge:GetPlayerWorldPosition()
    -- 1. Try Polestar Compat layer if active
    local okP, P = self:IsPolestarAvailable()
    if okP and P.Compat and P.Compat.GetPlayerWorldPosition then
        local ok, c, wx, wy = pcall(P.Compat.GetPlayerWorldPosition)
        if ok and c ~= nil and wx and wy then
            return c, wx, wy
        end
    end
    if okP and P.Maps and P.Maps.Compat and P.Maps.Compat.GetPlayerWorldPosition then
        local ok, c, wx, wy = pcall(P.Maps.Compat.GetPlayerWorldPosition)
        if ok and c ~= nil and wx and wy then
            return c, wx, wy
        end
    end

    -- 2. Modern WoW C_Map Vector Engine
    if C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition and C_Map.GetWorldPosFromMapPos then
        local mapID = C_Map.GetBestMapForUnit("player")
        if mapID then
            local pos = C_Map.GetPlayerMapPosition(mapID, "player")
            if pos then
                local px, py = nil, nil
                if pos.GetXY then
                    px, py = pos:GetXY()
                elseif pos.x and pos.y then
                    px, py = pos.x, pos.y
                end
                if px and py and px > 0 and py > 0 then
                    local sVec = GetScratchVector(px, py)
                    local ok, continent, worldVec = pcall(C_Map.GetWorldPosFromMapPos, mapID, sVec)
                    if ok and continent ~= nil and worldVec then
                        local wx, wy = nil, nil
                        if worldVec.GetXY then
                            wx, wy = worldVec:GetXY()
                        elseif worldVec.x and worldVec.y then
                            wx, wy = worldVec.x, worldVec.y
                        end
                        if wx and wy then
                            return continent, wx, wy
                        end
                    end
                end
            end
        end
    end

    -- 3. UnitPosition fallback
    if UnitPosition then
        local ok, x, y, z, inst = pcall(UnitPosition, "player")
        if ok and x and y and inst ~= nil then
            return inst, x, y
        end
    end

    return nil, nil, nil
end

function TravelBridge:GetWorldDistance(c1, x1, y1, c2, x2, y2)
    if not c1 or not x1 or not y1 or not c2 or not x2 or not y2 then return math.huge end
    if c1 ~= c2 then return math.huge end
    local dx = x1 - x2
    local dy = y1 - y2
    return math.sqrt(dx * dx + dy * dy)
end

-- ============================================================================
-- Transit API (Boats, Zeppelins, Deeprun Tram, Lifts)
-- ============================================================================

-- Returns waitSeconds, rideSeconds, isTimed
function TravelBridge:GetNextDeparture(kind, id, side)
    local okP, P = self:IsPolestarAvailable()
    if okP and P.Transit and P.Transit.NextDeparture then
        local now = (P.Transit.Now and P.Transit.Now()) or GetServerTime()
        local ok, wait, ride, timed = pcall(P.Transit.NextDeparture, kind, id, now, side)
        if ok and wait ~= nil then
            return wait, ride, timed
        end
    end

    local TM = GLF.Modules.TransitManager
    if TM and TM.GetNextDeparture then
        return TM:GetNextDeparture(kind, id, side)
    end
    return nil, nil, false
end

-- Returns arriveInSeconds (0 = docked now), departInSeconds, isTimed
function TravelBridge:GetNextArrival(kind, id, side)
    local okP, P = self:IsPolestarAvailable()
    if okP and P.Transit and P.Transit.NextArrival then
        local now = (P.Transit.Now and P.Transit.Now()) or GetServerTime()
        local ok, arriveIn, departIn = pcall(P.Transit.NextArrival, kind, id, now, side)
        if ok and arriveIn ~= nil then
            return arriveIn, departIn, true
        end
    end

    local TM = GLF.Modules.TransitManager
    if TM and TM.GetNextArrival then
        return TM:GetNextArrival(kind, id, side)
    end
    return nil, nil, false
end

-- Returns human-readable caption string (e.g. "Next boat in 1:20", "Boat docked, leaves in 0:40")
function TravelBridge:GetTransitCaption(kind, id, side)
    local okP, P = self:IsPolestarAvailable()
    if okP and P.Transit and P.Transit.Caption then
        local now = (P.Transit.Now and P.Transit.Now()) or GetServerTime()
        local ok, caption = pcall(P.Transit.Caption, kind, id, now, side)
        if ok and caption and caption ~= "" then
            return caption
        end
    end

    local TM = GLF.Modules.TransitManager
    if TM and TM.GetCaption then
        return TM:GetCaption(kind, id, side)
    end
    return nil
end

-- ============================================================================
-- Flight Taxi API (Learned & Dijkstra Estimates)
-- ============================================================================

-- Returns seconds, source ("learned" | "estimate")
function TravelBridge:GetFlightDuration(fromNodeId, toNodeId, fromName, toName)
    local okP, P = self:IsPolestarAvailable()
    if okP and P.Maps and P.Maps.FlightSeconds then
        local ok, secs, src = pcall(P.Maps.FlightSeconds, fromNodeId, toNodeId, fromName, toName)
        if ok and secs and secs > 0 then
            return secs, src or "learned"
        end
    end

    local FT = GLF.Modules.FlightTracker
    if FT and FT.GetFlightDuration then
        return FT:GetFlightDuration(fromNodeId, toNodeId, fromName, toName)
    end
    return nil, nil
end

-- Detects whether player is near a dock/tram platform within maxDistance yards
function TravelBridge:GetDockNearPlayer(maxDistance)
    local TM = GLF.Modules.TransitManager
    if TM and TM.GetDockNearPlayer then
        return TM:GetDockNearPlayer(maxDistance)
    end
    return nil
end

-- Detects whether player is currently riding a transport (boat, zeppelin, tram)
function TravelBridge:GetActiveTransitRide()
    local okP, P = self:IsPolestarAvailable()
    if okP and P.Transit and P.Transit.Riding then
        local now = (P.Transit.Now and P.Transit.Now()) or GetServerTime()
        local ok, ride = pcall(P.Transit.Riding, now)
        if ok and type(ride) == "table" and ride.arriveIn then
            return {
                kind = ride.kind or "boat",
                route = ride.route,
                dock = ride.dock or "Destination",
                arriveIn = math.floor(ride.arriveIn + 0.5),
                source = "polestar",
            }
        end
    end

    local TM = GLF.Modules.TransitManager
    if TM and TM.GetActiveRide then
        return TM:GetActiveRide()
    end
    return nil
end
