-- Guild Ledger: Forever - Modules/Travel/TransitManager.lua
-- Standalone Transit Engine & Sightings Coordinator (Deeprun Tram, Boats, Zeppelins, Lifts)
-- Sourced from CMaNGOS / Polestar GPL-3.0 data models with Zero-Flood Guild P2P Sync

local ADDON_NAME, GLF = ...
local TransitManager = {}
GLF.Modules = GLF.Modules or {}
GLF.Modules.TransitManager = TransitManager

local MAX_SIGHTING_AGE = 6 * 3600 -- 6 hours validity (server restarts reset loop phases)
local DOCK_DETECTION_RADIUS = 38  -- Tight 38 yards from pier endpoint / station center to prevent false triggers
local BROADCAST_QUIET_PERIOD = 600 -- 10 minutes local throttling per route before re-broadcasting

local docks = {}
local lastBroadcast = {}
local pendingBroadcasts = {} -- routeId -> { timer, epoch, period, seen, confidence }
local lastReqSent = {}       -- routeId -> GetTime()
local observerTicker = nil

TransitManager.lastTramY = nil
TransitManager.wasRidingTram = nil
TransitManager.lastDockAlert = {}

local function FormatTime(seconds)
    if GLF and GLF.FormatTime then return GLF:FormatTime(seconds) end
    seconds = math.max(0, math.floor((seconds or 0) + 0.5))
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

-- High-Precision Sub-Millisecond Server Clock Synchronization
local serverTimeOffset = nil
local lastServerSec = nil

local function GetServerTimeMs()
    local s = (GetServerTime and GetServerTime()) or 0
    local g = (GetTime and GetTime()) or 0
    if not serverTimeOffset or (lastServerSec and s > lastServerSec) then
        serverTimeOffset = s - g
        lastServerSec = s
    elseif not lastServerSec then
        lastServerSec = s
        serverTimeOffset = s - g
    end
    return math.floor((g + serverTimeOffset) * 1000 + 0.5)
end

local function ResetRideCalibration(self, routeId)
    if self.timedRides then
        if routeId then
            self.timedRides[routeId] = nil
        else
            self.timedRides = nil
        end
    end
    if self.rideSamples then
        if routeId then
            self.rideSamples[routeId] = nil
        else
            self.rideSamples = nil
        end
    end
end
TransitManager.ResetRideCalibration = ResetRideCalibration

-- ============================================================================
-- Database & Initialization
-- ============================================================================
function TransitManager:EnsureDB()
    local gdb = GLF:GetGuildDB()
    if not gdb then return nil end
    gdb.transit = gdb.transit or {}
    gdb.transit.sightings = gdb.transit.sightings or {}
    return gdb.transit
end

function TransitManager:PurgeSightings()
    local tdb = self:EnsureDB()
    if tdb and tdb.sightings then
        tdb.sightings["path-11616"] = nil
        tdb.sightings["boat-stormwind-auberdine"] = nil
    end
    if _G.PolestarDB and type(_G.PolestarDB.transit) == "table" then
        for realmKey, pt in pairs(_G.PolestarDB.transit) do
            if type(pt) == "table" then
                pt["path-11616"] = nil
                pt["boat-stormwind-auberdine"] = nil
            end
        end
    end
    if _G.Polestar and _G.Polestar.Transit and _G.Polestar.Transit.ForgetSightings then
        pcall(_G.Polestar.Transit.ForgetSightings)
    end
end

function TransitManager:Init()
    local tdb = self:EnsureDB()
    if tdb and not tdb.purgedV173b then
        tdb.purgedV173b = true
        self:PurgeSightings()
    end

    self:BuildDockIndex()

    -- Register SyncEngine handler for peer sightings
    if GLF.SyncEngine and GLF.SyncEngine.RegisterHandler then
        GLF.SyncEngine:RegisterHandler("TR_SIGHT", function(engine, body, channel, sender)
            TransitManager:OnSyncSighting(body, sender)
        end)
    end

    -- Run live 0.5-second transit ticker for responsive ride sampling & platform timing
    if C_Timer and C_Timer.NewTicker then
        observerTicker = C_Timer.NewTicker(0.5, function()
            TransitManager:UpdateTransitLoop()
        end)
    end
end

-- ============================================================================
-- Dock & Station Geometry Index
-- ============================================================================
function TransitManager:BuildDockIndex()
    docks = {}
    local data = GLF.Data and GLF.Data.Transports
    if not data then return end

    for _, t in ipairs(data) do
        local id = t.id
        local kind = t.kind or "boat"
        -- Side A
        if t.a then
            local da = {
                serviceId = id,
                kind = kind,
                side = "a",
                stationName = t.a[1],
                destinationName = (t.b and t.b[1]) or "Destination",
                continent = t.a[2],
                wx = t.a[3],
                wy = t.a[4],
                mapId = t.a[5],
                dockX = t.a[6],
                dockY = t.a[7],
                waitSec = t.waitA or 180,
                rideSec = t.ab or 120,
                circuit = t.circuit,
                nextLeg = t.nextLeg,
            }
            table.insert(docks, da)
        end
        -- Side B (Only for bidirectional transports)
        if t.b and not t.oneWay then
            local db = {
                serviceId = id,
                kind = kind,
                side = "b",
                stationName = t.b[1],
                destinationName = (t.a and t.a[1]) or "Destination",
                continent = t.b[2],
                wx = t.b[3],
                wy = t.b[4],
                mapId = t.b[5],
                dockX = t.b[6],
                dockY = t.b[7],
                waitSec = t.waitB or 180,
                rideSec = t.ba or 120,
            }
            table.insert(docks, db)
        end
    end
end

-- Returns nearest dock table if player or coordinate is standing within maxDistance yards
function TransitManager:GetDockNearCoords(mapID, x, y, maxDistance)
    maxDistance = maxDistance or DOCK_DETECTION_RADIUS
    if not mapID or not x or not y then return nil end

    -- Convert normalized map coordinates (0..1) to world position using C_Map
    if C_Map and C_Map.GetWorldPosFromMapPos then
        local sVec = (CreateVector2D and CreateVector2D(x, y)) or { x = x, y = y }
        local ok, c, worldVec = pcall(C_Map.GetWorldPosFromMapPos, mapID, sVec)
        if ok and c ~= nil and worldVec then
            local wx, wy = (worldVec.GetXY and worldVec:GetXY()) or worldVec.x, worldVec.y
            if wx and wy then
                local bestDock, bestDistSq = nil, 999999
                local maxDistSq = maxDistance * maxDistance
                for _, d in ipairs(docks) do
                    if d.kind ~= "tram" and d.continent == c and d.wx and d.wy then
                        local dx = wx - d.wx
                        local dy = wy - d.wy
                        local distSq = dx * dx + dy * dy
                        if distSq <= maxDistSq and distSq < bestDistSq then
                            bestDistSq = distSq
                            bestDock = d
                        end
                    end
                end
                if bestDock then
                    return bestDock, math.sqrt(bestDistSq)
                end
            end
        end
    end

    return nil
end

-- ============================================================================
-- Geometric Phase & Route Helpers (Boats, Zeppelins, Airships, Tram)
-- ============================================================================
local AGREE = 4000
local AGREE_LIFT = 1000
local CLEAR_LEAD = 1.25

-- Every phase (ms) at which a route passes within reach of the position while moving
local function phases(route, map, x, y, z, out)
    out = out or {}
    local near = (route.kind == "lift" and 12 or 50)
    local nearSq = near * near
    local frames = route and route.frames
    if not frames or #frames < 2 then return out end

    for i = 1, #frames - 1 do
        local a, b = frames[i], frames[i + 1]
        if a[3] == map and (a[6] or 0) == 0 then
            local dx = b[4] - a[4]
            local dy = b[5] - a[5]
            local dz = 0
            local oz = 0
            if z and a[7] and b[7] then
                dz = b[7] - a[7]
                oz = z - a[7]
            end
            local lenSq = dx * dx + dy * dy + dz * dz
            if lenSq > 0 then
                local t = math.min(1, math.max(0, ((x - a[4]) * dx + (y - a[5]) * dy + oz * dz) / lenSq))
                if t > 0 and t < 1 then
                    local px = a[4] + t * dx - x
                    local py = a[5] + t * dy - y
                    local pz = t * dz - oz
                    if px * px + py * py + pz * pz <= nearSq then
                        out[#out + 1] = a[2] + t * (b[1] - a[2])
                    end
                end
            end
        end
    end
    return out
end

-- The epoch most samples of one ride agree on via consensus clustering
local function fitEpoch(route, samples)
    if not route or not route.period or not samples or #samples == 0 then return nil, 0 end
    local period, offsets = route.period, {}
    local fit = route.fit or {}
    local agree = (route.kind == "lift" and AGREE_LIFT or AGREE)
    for _, sample in ipairs(samples) do
        if sample.phases then
            for _, p in ipairs(sample.phases) do
                offsets[#offsets + 1] = { offset = (sample.now - p) % period, now = sample.now }
            end
        end
    end

    local best, support = nil, 0
    for _, center in ipairs(offsets) do
        local members, sum, first, last = 0, 0, 999999999999, -999999999999
        for _, other in ipairs(offsets) do
            local delta = (other.offset - center.offset + period / 2) % period - period / 2
            if delta <= agree / 2 and delta >= -agree / 2 then
                members = members + 1
                sum = sum + delta
                if other.now < first then first = other.now end
                if other.now > last then last = other.now end
            end
        end
        if members > support and (last - first) >= (fit.span or 25000) then
            best = (center.offset + sum / members) % period
            support = members
        end
    end

    local minSamples = fit.samples or 8
    if support < minSamples then
        return nil, support
    end
    return best, support
end

-- Stop arithmetic: visit calculation
local function visit(period, stop, phase, board)
    local arrive = stop[1]
    local stay = (stop[2] - arrive) % period
    local since = (phase - arrive) % period
    local arriveIn
    if since < stay then
        arriveIn = 0
        if stay - since >= (board or 0) then
            return 0, stay - since
        end
        arriveIn = period - since
    else
        arriveIn = (arrive - phase) % period
        if arriveIn + stay < (board or 0) then
            arriveIn = arriveIn + period
        end
    end
    return arriveIn, arriveIn + stay
end

local function rideFrom(route, i, to)
    local best, depart, period = 999999999, route.stops[i][2], route.period
    for _, j in ipairs(to) do
        local r = (route.stops[j][1] - depart) % period
        if r < best then best = r end
    end
    return best
end

local SIDES = { a = "a", b = "b", top = "a", bottom = "b" }

local function timedFrom(s, from, now, board, preOverride)
    local to = (from == "a" and "b" or "a")
    local preSec = (preOverride ~= nil) and preOverride or (s.pre or 0)
    local t = (now > 100000000000) and (now + (preSec * 1000)) or ((now + preSec) * 1000)
    local routes = GLF.Data and GLF.Data.TransitRoutes
    local bestD, bestA, bestR, bestRouteId
    for _, part in ipairs(s.routes or {}) do
        local rId = part.route
        local route = routes and routes[rId]
        local anchor = route and TransitManager:GetSighting(rId)
        if anchor and anchor.epoch then
            local phase = (t - anchor.epoch) % route.period
            for _, i in ipairs(part[from] or {}) do
                local stop = route.stops and route.stops[i]
                if stop then
                    local arriveIn, departIn = visit(route.period, stop, phase, board)
                    if not bestD or departIn < bestD then
                        bestD = departIn
                        bestA = arriveIn
                        bestR = rideFrom(route, i, part[to] or {})
                        bestRouteId = rId
                    end
                end
            end
        end
    end
    return bestD, bestA, bestR, bestRouteId
end

local function soonest(s, side, now, board, preOverride)
    local from = SIDES[side]
    if from then return timedFrom(s, from, now, board, preOverride) end
    local d, a, r, rid = timedFrom(s, "a", now, board, preOverride)
    local d2, a2, r2, rid2 = timedFrom(s, "b", now, board, preOverride)
    if d2 and (not d or d2 < d) then return d2, a2, r2, rid2 end
    return d, a, r, rid
end

local function CalculateTransitProgress(srv, part, route, phase)
    if not route or not route.stops or not route.period or route.period <= 0 then
        return nil
    end

    local bestArriveIn = nil
    local destStopIdx = nil

    for i, stop in ipairs(route.stops) do
        local arriveMs = stop[1]
        local arrIn = (arriveMs - phase) % route.period
        if arrIn > 0 and (not bestArriveIn or arrIn < bestArriveIn) then
            bestArriveIn = arrIn
            destStopIdx = i
        end
    end

    if not destStopIdx then
        destStopIdx = 1
        bestArriveIn = (route.stops[1][1] - phase) % route.period
    end

    local numStops = #route.stops
    local prevStopIdx = (destStopIdx == 1) and numStops or (destStopIdx - 1)
    local prevStop = route.stops[prevStopIdx]
    local destStop = route.stops[destStopIdx]

    local legDurationMs = 120000
    if prevStop and destStop then
        legDurationMs = (destStop[1] - prevStop[2]) % route.period
    end
    local legDurationSec = math.max(30, math.floor(legDurationMs / 1000 + 0.5))
    local arriveInSec = math.max(0, math.floor(bestArriveIn / 1000 + 0.5))
    local progress = math.min(1.0, math.max(0.0, 1.0 - (arriveInSec / legDurationSec)))

    -- Match destination name (prioritize stopNames for multi-stop circuits)
    local destName = nil
    if route.stopNames and route.stopNames[destStopIdx] then
        destName = route.stopNames[destStopIdx]
    elseif srv and srv.ends then
        if part.a then
            for _, idx in ipairs(part.a) do
                if idx == destStopIdx then destName = srv.ends[1] break end
            end
        end
        if not destName and part.b then
            for _, idx in ipairs(part.b) do
                if idx == destStopIdx then destName = srv.ends[2] break end
            end
        end
        if not destName then
            destName = srv.ends[2] or srv.ends[1]
        end
    end

    return destName or ((GLF.L and GLF.L["TRAVEL_DESTINATION_DEFAULT"]) or "Destination"), arriveInSec, legDurationSec, progress, destStop
end

-- 1:1 Ported Voyager Pier Polygons (Exact live-measured piers & zeppelin towers)
local PIER_ZONES = {
    {
        name = "Stormwind Harbor",
        inst = 0,
        services = {
            { serviceId = "boat-stormwind-auberdine", side = "a" },
        },
        pts = { {-8616.9, 1238.0}, {-8588.9, 1253.0}, {-8632.0, 1338.2}, {-8659.3, 1323.7} },
    },
    {
        name = "Auberdine [1] Menethil",
        inst = 1,
        services = {
            { serviceId = "boat-auberdine-menethil", side = "a", badge = "[1] " },
        },
        pts = { {6487.2, 787.9}, {6416.3, 810.4}, {6421.5, 827.7}, {6492.8, 805.3} },
    },
    {
        name = "Auberdine [2] Stormwind",
        inst = 1,
        services = {
            { serviceId = "boat-stormwind-auberdine", side = "b", badge = "[2] " },
        },
        pts = { {6493.0, 804.7}, {6535.1, 932.3}, {6552.8, 926.4}, {6510.9, 800.2} },
    },
    {
        name = "Auberdine [3] Rut'theran",
        inst = 1,
        services = {
            { serviceId = "boat-auberdine-ruttheran", side = "a", badge = "[3] " },
        },
        pts = { {6511.2, 799.9}, {6585.7, 776.4}, {6580.1, 758.5}, {6505.3, 782.5} },
    },
    {
        name = "Auberdine (Main Pier)",
        inst = 1,
        services = {
            { serviceId = "boat-auberdine-menethil",  side = "a", badge = "[1] " },
            { serviceId = "boat-stormwind-auberdine", side = "b", badge = "[2] " },
            { serviceId = "boat-auberdine-ruttheran", side = "a", badge = "[3] " },
        },
        pts = { {6411.2, 559.9}, {6493.4, 805.2}, {6510.6, 799.9}, {6428.2, 554.2} },
    },
    {
        name = "Rut'theran Village (Seg 1)",
        inst = 1,
        services = { { serviceId = "boat-auberdine-ruttheran", side = "b" } },
        pts = { {8667.8, 980.4}, {8631.9, 995.9}, {8637.0, 1006.7}, {8672.3, 991.4} },
    },
    {
        name = "Rut'theran Village (Seg 2)",
        inst = 1,
        services = { { serviceId = "boat-auberdine-ruttheran", side = "b" } },
        pts = { {8632.2, 996.1}, {8597.4, 1006.4}, {8600.8, 1017.8}, {8637.5, 1006.5} },
    },
    {
        name = "Rut'theran Village (Seg 3)",
        inst = 1,
        services = { { serviceId = "boat-auberdine-ruttheran", side = "b" } },
        pts = { {8597.4, 1006.4}, {8544.3, 1015.5}, {8546.0, 1027.6}, {8600.7, 1017.8} },
    },
    {
        name = "Menethil [1] Southshore/Auberdine (Seg 1)",
        inst = 0,
        services = { { serviceId = "boat-menethil-southshore", side = "a", badge = "[1] " } },
        pts = { {-3743.5, -708.9}, {-3787.0, -633.2}, {-3770.4, -623.2}, {-3723.9, -696.7} },
    },
    {
        name = "Menethil [1] Southshore/Auberdine (Seg 2)",
        inst = 0,
        services = { { serviceId = "boat-menethil-southshore", side = "a", badge = "[1] " } },
        pts = { {-3758.8, -642.9}, {-3770.4, -623.2}, {-3718.5, -594.4}, {-3708.4, -611.8} },
    },
    {
        name = "Menethil [1] Southshore/Auberdine (Seg 3)",
        inst = 0,
        services = { { serviceId = "boat-menethil-southshore", side = "a", badge = "[1] " } },
        pts = { {-3737.6, -604.4}, {-3751.8, -580.1}, {-3729.2, -567.4}, {-3718.5, -594.3} },
    },
    {
        name = "Menethil [1] Southshore/Auberdine (Seg 4)",
        inst = 0,
        services = { { serviceId = "boat-menethil-southshore", side = "a", badge = "[1] " } },
        pts = { {-3720.5, -591.2}, {-3716.7, -589.0}, {-3729.3, -567.4}, {-3733.9, -570.0} },
    },
    {
        name = "Menethil [2] Theramore (Seg 1)",
        inst = 0,
        services = { { serviceId = "boat-menethil-theramore", side = "a", badge = "[2] " } },
        pts = { {-3837.2, -765.6}, {-3926.3, -620.2}, {-3907.9, -608.7}, {-3818.7, -755.6} },
    },
    {
        name = "Menethil [2] Theramore (Seg 2)",
        inst = 0,
        services = { { serviceId = "boat-menethil-theramore", side = "a", badge = "[2] " } },
        pts = { {-3906.7, -608.1}, {-3858.3, -579.4}, {-3847.6, -597.8}, {-3897.1, -626.3} },
    },
    {
        name = "Menethil [2] Theramore (Seg 3)",
        inst = 0,
        services = { { serviceId = "boat-menethil-theramore", side = "a", badge = "[2] " } },
        pts = { {-3904.9, -606.6}, {-3907.3, -602.2}, {-3887.4, -590.7}, {-3884.5, -596.1} },
    },
    {
        name = "Menethil Harbor (Main Pier)",
        inst = 0,
        services = {
            { serviceId = "boat-menethil-southshore", side = "a", badge = "[1] " },
            { serviceId = "boat-menethil-theramore",  side = "a", badge = "[2] " },
        },
        pts = { {-3722.3, -696.8}, {-3710.2, -713.8}, {-3827.9, -784.8}, {-3836.7, -766.5} },
    },
    {
        name = "Theramore Isle (Seg 1)",
        inst = 1,
        services = { { serviceId = "boat-menethil-theramore", side = "b" } },
        pts = { {-3955.1, -4744.2}, {-3934.7, -4722.7}, {-3919.8, -4738.2}, {-3940.3, -4759.3} },
    },
    {
        name = "Theramore Isle (Seg 2)",
        inst = 1,
        services = { { serviceId = "boat-menethil-theramore", side = "b" } },
        pts = { {-3940.3, -4759.3}, {-3954.0, -4775.9}, {-4052.5, -4679.3}, {-4037.8, -4664.2} },
    },
    {
        name = "Theramore Isle (Seg 3)",
        inst = 1,
        services = { { serviceId = "boat-menethil-theramore", side = "b" } },
        pts = { {-3994.5, -4733.9}, {-3999.2, -4738.1}, {-4015.0, -4723.6}, {-4010.2, -4718.6} },
    },
    {
        name = "Theramore Isle (Seg 4)",
        inst = 1,
        services = { { serviceId = "boat-menethil-theramore", side = "b" } },
        pts = { {-3997.9, -4705.2}, {-3892.8, -4595.4}, {-3877.1, -4610.1}, {-3981.5, -4719.9} },
    },
    {
        name = "Southshore",
        inst = 0,
        services = { { serviceId = "boat-southshore-auberdine", side = "a" } },
        pts = { {-1090.3, -541.6}, {-972.0, -533.5}, {-970.4, -551.1}, {-1088.7, -562.7} },
    },
    {
        name = "Valanaar Skydocks (Dalaran)",
        inst = 2991,
        services = { { serviceId = "airship-zephras-dalaran", side = "a" } },
        pts = { {1951.9, 631.8}, {1961.2, 615.9}, {1864.3, 561.0}, {1855.7, 576.6} },
    },
    {
        name = "Valanaar Skydocks (Mulgore)",
        inst = 2991,
        services = { { serviceId = "airship-zephras-mulgore", side = "a" } },
        pts = { {2004.6, 985.4}, {1957.2, 1001.2}, {1962.8, 1018.6}, {2010.9, 1001.8} },
    },
    {
        name = "Dalaran Airship Dock (Seg 1)",
        inst = 0,
        services = { { serviceId = "airship-zephras-dalaran", side = "b" } },
        pts = { {535.3, 419.9}, {481.1, 391.5}, {468.4, 430.4}, {528.8, 440.3} },
    },
    {
        name = "Dalaran Airship Dock (Seg 2)",
        inst = 0,
        services = { { serviceId = "airship-zephras-dalaran", side = "b" } },
        pts = { {528.2, 439.7}, {462.1, 473.6}, {468.1, 430.4}, {501.8, 429.6} },
    },
    {
        name = "Dalaran Airship Dock (Seg 3)",
        inst = 0,
        services = { { serviceId = "airship-zephras-dalaran", side = "b" } },
        pts = { {534.3, 420.0}, {503.8, 356.0}, {480.6, 391.4}, {507.6, 412.1} },
    },
    {
        name = "Mulgore Airship Dock (Skywatcher Plateau)",
        inst = 1,
        ordered = true,
        services = { { serviceId = "airship-zephras-mulgore", side = "b" } },
        pts = { {-795.4, 374.4}, {-750.2, 405.7}, {-741.8, 393.6}, {-786.2, 361.8} },
    },
    {
        name = "Ratchet",
        inst = 1,
        ordered = true,
        services = { { serviceId = "boat-bootybay-ratchet", side = "b" } },
        pts = { {-955.0, -3762.5}, {-990.6, -3821.1}, {-982.0, -3827.1}, {-989.7, -3836.2}, {-1007.1, -3824.4}, {-963.8, -3756.1} },
    },
    {
        name = "Booty Bay",
        inst = 0,
        ordered = true,
        services = { { serviceId = "boat-bootybay-ratchet", side = "a" } },
        pts = { {-14293.3, 513.4}, {-14309.9, 519.6}, {-14293.1, 563.7}, {-14281.7, 571.1}, {-14277.0, 569.8}, {-14274.3, 556.0} },
    },
    {
        name = "Steamwheedle Port",
        inst = 1,
        ordered = true,
        services = { { serviceId = "boat-tanaris-powderfuse", side = "a" } },
        pts = { {-6949.1, -4845.0}, {-6950.4, -4865.4}, {-6979.4, -4864.8}, {-6981.1, -4882.1}, {-6941.8, -4885.5}, {-6943.8, -4936.2}, {-6924.5, -4937.1}, {-6920.9, -4886.6}, {-6904.8, -4886.5}, {-6903.0, -4869.3}, {-6931.2, -4866.1}, {-6930.0, -4846.2} },
    },
    {
        name = "Powderfuse Port",
        inst = 0,
        ordered = true,
        services = { { serviceId = "boat-tanaris-powderfuse", side = "b" } },
        pts = { {-8231.3, -5785.6}, {-8217.9, -5759.1}, {-8254.2, -5737.7}, {-8247.0, -5725.5}, {-8209.2, -5746.6}, {-8195.0, -5718.8}, {-8184.1, -5724.7}, {-8221.4, -5791.1} },
    },
    {
        name = "Orgrimmar [1] Undercity",
        inst = 1,
        ordered = true,
        services = { { serviceId = "zeppelin-orgrimmar-undercity", side = "a", badge = "[1] " } },
        pts = { {1336.3, -4656.4}, {1319.1, -4661.8}, {1319.0, -4636.4}, {1336.9, -4644.9} },
    },
    {
        name = "Orgrimmar [2] Grom'gol",
        inst = 1,
        ordered = true,
        services = { { serviceId = "zeppelin-orgrimmar-gromgol", side = "a", badge = "[2] " } },
        pts = { {1345.9, -4642.1}, {1356.8, -4628.5}, {1372.5, -4648.3}, {1353.0, -4651.7} },
    },
    {
        name = "Orgrimmar Tower (Center)",
        inst = 1,
        ordered = true,
        services = {
            { serviceId = "zeppelin-orgrimmar-undercity", side = "a", badge = "[1] " },
            { serviceId = "zeppelin-orgrimmar-gromgol",   side = "a", badge = "[2] " },
        },
        pts = { {1345.7, -4642.6}, {1352.4, -4651.7}, {1346.7, -4658.7}, {1336.9, -4656.5}, {1337.4, -4645.5} },
    },
    {
        name = "Undercity [1] Orgrimmar",
        inst = 0,
        ordered = true,
        services = { { serviceId = "zeppelin-orgrimmar-undercity", side = "b", badge = "[1] " } },
        pts = { {2072.1, 290.1}, {2069.9, 281.1}, {2068.7, 280.7}, {2067.7, 274.2}, {2061.3, 275.4}, {2063.0, 281.9}, {2061.6, 282.6}, {2063.0, 291.7} },
    },
    {
        name = "Undercity [2] Grom'gol",
        inst = 0,
        ordered = true,
        services = { { serviceId = "zeppelin-undercity-gromgol", side = "a", badge = "[2] " } },
        pts = { {2063.8, 249.7}, {2055.3, 251.6}, {2051.6, 237.3}, {2061.5, 234.8} },
    },
    {
        name = "Undercity Tower (Center)",
        inst = 0,
        ordered = true,
        services = {
            { serviceId = "zeppelin-orgrimmar-undercity", side = "b", badge = "[1] " },
            { serviceId = "zeppelin-undercity-gromgol",   side = "a", badge = "[2] " },
        },
        pts = { {2067.0, 273.9}, {2061.4, 275.2}, {2057.1, 274.5}, {2053.0, 272.0}, {2050.4, 266.7}, {2051.5, 258.8}, {2053.0, 255.1}, {2057.9, 251.2}, {2062.7, 250.5}, {2071.1, 255.1}, {2075.9, 265.4}, {2074.2, 270.0}, {2066.8, 275.2} },
    },
    {
        name = "Grom'gol [1] Orgrimmar",
        inst = 0,
        ordered = true,
        services = { { serviceId = "zeppelin-orgrimmar-gromgol", side = "b", badge = "[1] " } },
        pts = { {-12432.9, 215.7}, {-12443.2, 232.6}, {-12457.6, 212.2}, {-12440.6, 206.8} },
    },
    {
        name = "Grom'gol [2] Undercity",
        inst = 0,
        ordered = true,
        services = { { serviceId = "zeppelin-undercity-gromgol", side = "b", badge = "[2] " } },
        pts = { {-12405.8, 193.3}, {-12423.9, 200.9}, {-12424.3, 212.4}, {-12407.7, 218.3} },
    },
    {
        name = "Grom'gol Tower (Center)",
        inst = 0,
        ordered = true,
        services = {
            { serviceId = "zeppelin-orgrimmar-gromgol", side = "b", badge = "[1] " },
            { serviceId = "zeppelin-undercity-gromgol", side = "b", badge = "[2] " },
        },
        pts = { {-12424.5, 212.6}, {-12424.2, 201.3}, {-12433.0, 198.9}, {-12439.9, 206.3}, {-12433.2, 214.9}, {-12424.5, 212.6} },
    },
}

-- Sort legacy 4-point convex quads counter-clockwise; preserve exact perimeter order for N-point (ordered = true) polygons!
local function PreparePierZones()
    for _, zone in ipairs(PIER_ZONES) do
        local pts = zone.pts
        if pts and #pts >= 3 and not zone.ordered then
            local cx, cy = 0, 0
            for i = 1, #pts do cx = cx + pts[i][1]; cy = cy + pts[i][2] end
            cx, cy = cx / #pts, cy / #pts
            table.sort(pts, function(a, b)
                return math.atan2(a[2] - cy, a[1] - cx) < math.atan2(b[2] - cy, b[1] - cx)
            end)
        end
    end
end
PreparePierZones()

local function PointInPolygon(px, py, pts)
    local inside = false
    local j = #pts
    for i = 1, #pts do
        local xi, yi = pts[i][1], pts[i][2]
        local xj, yj = pts[j][1], pts[j][2]
        if ((yi > py) ~= (yj > py)) and (px < (xj - xi) * (py - yi) / ((yj - yi) + 1e-9) + xi) then
            inside = not inside
        end
        j = i
    end
    return inside
end

local function HasExplicitPierZone(serviceId, side)
    for _, z in ipairs(PIER_ZONES) do
        for _, srv in ipairs(z.services or {}) do
            if srv.serviceId == serviceId and srv.side == side then return true end
        end
    end
    return false
end

local function FindDockEntry(serviceId, side)
    for _, d in ipairs(docks) do
        if d.serviceId == serviceId and d.side == side then return d end
    end
    return nil
end

function TransitManager:GetDocksAtPlayer(maxDistance)
    maxDistance = maxDistance or DOCK_DETECTION_RADIUS

    local ux, uy, uz, uinst
    local TB = GLF.Modules and GLF.Modules.TravelBridge
    if TB and TB.GetPlayerWorldPosition then
        uinst, ux, uy = TB:GetPlayerWorldPosition()
    end
    if not ux and UnitPosition then
        local ok, x, y, z, inst = pcall(UnitPosition, "player")
        if ok and x and y then
            ux, uy, uz, uinst = x, y, z, inst
        end
    end

    local zone = (GetRealZoneText and GetRealZoneText()) or ""
    local isInsideTram = (uinst == 369) or (IsInInstance and IsInInstance() and (string.find(zone, "Deeprun") or string.find(zone, "Mélységi")))

    -- Deeprun Tram: exact Voyager platform threshold (ux <= 42.5, not in tunnel 75 < uy < 2435)
    if isInsideTram then
        if ux and uy then
            if ux > 42.5 or (uy > 75 and uy < 2435) then
                return nil
            end
            local side = (uy >= 1250) and "a" or "b"
            return { {
                serviceId = "tram-stormwind-ironforge", kind = "tram", side = side,
                stationName = (side == "a") and "Stormwind" or "Ironforge",
                destinationName = (side == "a") and "Ironforge" or "Stormwind",
                waitSec = 59, rideSec = 74, isPierZone = true, badgePrefix = "",
            } }
        end
        return nil
    end

    if not ux or not uy or uinst == nil then return nil end
    if IsSwimming and IsSwimming() then return nil end

    -- 1. Precision N-point pier polygon check (supports multi-boat piers like Auberdine / Menethil / Zeppelin Towers)
    for _, z in ipairs(PIER_ZONES) do
        if z.inst == uinst and PointInPolygon(ux, uy, z.pts) then
            local list = {}
            for _, srv in ipairs(z.services or {}) do
                local d = FindDockEntry(srv.serviceId, srv.side)
                if d then
                    local pierGroup = string.gsub(z.name or "", "%s*%(Seg%s+%d+%)$", "")
                    list[#list + 1] = {
                        serviceId = d.serviceId, kind = d.kind, side = d.side,
                        stationName = d.stationName, destinationName = d.destinationName,
                        waitSec = d.waitSec, rideSec = d.rideSec,
                        circuit = d.circuit, nextLeg = d.nextLeg,
                        isPierZone = true, badgePrefix = srv.badge or "",
                        pierZoneName = pierGroup,
                    }
                end
            end
            if #list > 0 then return list end
        end
    end

    -- 2. Docked vessel deck check for explicit pier zones (36 yd moored boarding deck)
    for _, d in ipairs(docks) do
        if d.kind ~= "tram" and d.continent == uinst and d.wx and d.wy and HasExplicitPierZone(d.serviceId, d.side) then
            local dx, dy = ux - d.wx, uy - d.wy
            if (dx * dx + dy * dy) <= (36 * 36) then
                local arrSec, _, isTimed = self:GetNextArrival(d.kind, d.serviceId, d.side)
                if isTimed and arrSec == 0 then
                    d.isPierZone = true
                    d.badgePrefix = ""
                    return { d }
                end
            end
        end
    end

    -- 3. Fallback radius check ONLY for docks without an explicit pier polygon
    local bestDock = nil
    local bestDistSq = maxDistance * maxDistance
    for _, d in ipairs(docks) do
        if d.kind ~= "tram" and d.continent == uinst and d.wx and d.wy and not HasExplicitPierZone(d.serviceId, d.side) then
            local dx = ux - d.wx
            local dy = uy - d.wy
            local distSq = dx * dx + dy * dy
            if distSq <= bestDistSq then
                bestDistSq = distSq
                bestDock = d
            end
        end
    end
    if bestDock then
        bestDock.isPierZone = false
        bestDock.badgePrefix = ""
        return { bestDock }
    end

    return nil
end

function TransitManager:GetDockNearPlayer(maxDistance)
    local list = self:GetDocksAtPlayer(maxDistance)
    if list and list[1] then
        return list[1], 0
    end
    return nil, nil
end

-- ============================================================================
-- Sighting Store & Query
-- ============================================================================
function TransitManager:GetSighting(routeId)
    if not routeId then return nil end
    local now = GetServerTime()

    -- 1. Check if PolestarDB already holds a recent sighting across any realm key
    if _G.PolestarDB and type(_G.PolestarDB.transit) == "table" then
        for realmKey, pt in pairs(_G.PolestarDB.transit) do
            if type(pt) == "table" and pt[routeId] and type(pt[routeId]) == "table" then
                local s = pt[routeId]
                if s.epoch and s.seen and (now - s.seen <= MAX_SIGHTING_AGE) then
                    return s
                end
            end
        end
    end

    -- 2. Check local Guild Ledger database
    local tdb = self:EnsureDB()
    if not tdb or not tdb.sightings then return nil end
    local s = tdb.sightings[routeId]
    if s and (now - (s.seen or 0) <= MAX_SIGHTING_AGE) then
        return s
    end
    return nil
end

function TransitManager:RecordSighting(routeId, epoch, seenTimestamp, source, broadcast, confidence)
    if not routeId or not epoch then return false end
    local tdb = self:EnsureDB()
    if not tdb then return false end
    seenTimestamp = seenTimestamp or GetServerTime()
    confidence = confidence or 1

    local routes = GLF.Data and GLF.Data.TransitRoutes
    local route = routes and routes[routeId]
    local period = (route and route.period) or 480000

    local existing = tdb.sightings[routeId]
    if existing and existing.seen then
        local ageDiff = seenTimestamp - existing.seen
        -- If incoming sighting is older than what we have by more than 30s, reject
        if ageDiff < -30 then
            return false
        end

        local oldConf = existing.confidence or 1
        local newConf = confidence or 1

        -- Calculate circular phase difference modulo period
        local diff = math.abs((epoch - existing.epoch) % period)
        if diff > period / 2 then
            diff = period - diff
        end

        -- If existing measurement is fresh (< 20 min), protect high-confidence and smooth small jitter;
        -- if >= 20 min older, snap 100% to the fresh calibration to eliminate accumulated server-tick drift!
        if math.abs(ageDiff) < 1200 then
            -- Tip 3: Protect high-confidence sighting from low-confidence noise
            if newConf < oldConf and diff < 4000 then
                return false
            end

            -- Tip 3: If diff is small (< 3000 ms), smooth jitter using weighted average (70% existing / 30% new)
            -- This keeps the HUD countdown silky smooth without 1-2s teleporting jumps
            if diff < 3000 then
                local dPhase = (epoch - existing.epoch + period / 2) % period - period / 2
                epoch = (existing.epoch + (dPhase * 0.30)) % period
            end
        end
    end

    tdb.sightings[routeId] = {
        epoch = epoch,
        seen = seenTimestamp,
        source = source or "peer",
        confidence = confidence,
    }

    -- Trigger flood-protected Protocol 2 broadcast if local sighting
    if broadcast then
        self:ScheduleBroadcast(routeId, epoch, seenTimestamp, confidence)
    end
    return true
end

function TransitManager:ScheduleBroadcast(routeId, epoch, seenTimestamp, confidence)
    if not IsInGuild() then return end
    local routes = GLF.Data and GLF.Data.TransitRoutes
    local route = routes and routes[routeId]
    if not route or not route.period then return end

    local now = GetTime()
    if lastBroadcast[routeId] and (now - lastBroadcast[routeId] < 300) then
        return -- 5-minute anti-flood cooldown per route per player
    end

    -- Cancel any previously scheduled pending broadcast for this route
    if pendingBroadcasts[routeId] then
        if pendingBroadcasts[routeId].timer then
            pendingBroadcasts[routeId].timer:Cancel()
        end
        pendingBroadcasts[routeId] = nil
    end

    local period = route.period
    local jitter = 3.0 + (math.random() * 9.0) -- 3.0 to 12.0s random jitter spread

    local entry = {
        epoch = epoch,
        period = period,
        seen = seenTimestamp,
        confidence = confidence or 5,
    }

    entry.timer = C_Timer.NewTimer(jitter, function()
        pendingBroadcasts[routeId] = nil
        if not IsInGuild() then return end

        lastBroadcast[routeId] = GetTime()

        if GLF.SyncEngine and GLF.SyncEngine.QueueMessage then
            local payload = GLF.SyncEngine:EncodeMap({
                r = routeId,
                ep = math.floor(epoch),
                p = math.floor(period),
                ts = seenTimestamp,
                c = entry.confidence,
            })
            -- Broadcast via Protocol 2 (GLF2 prefix)
            GLF.SyncEngine:QueueMessage("TRANSIT_SIGHT", payload, "GUILD", nil, "TR:" .. routeId)
        end
    end)

    pendingBroadcasts[routeId] = entry
end

function TransitManager:OnSyncTransitSighting(data, sender)
    if not data or not data.r or not data.ep or not data.p then return end
    if sender == GLF:GetPlayerShortName() then return end

    local routeId = tostring(data.r)
    local peerEpoch = tonumber(data.ep)
    local period = tonumber(data.p)
    local seen = tonumber(data.ts) or GetServerTime()
    local confidence = tonumber(data.c) or 1

    if not peerEpoch or not period or period <= 0 then return end

    -- Swarm Echo Suppression: If we have a pending broadcast/reply for this route,
    -- and peer's epoch matches ours within 3s OR peer already shared an equally fresh/fresher sighting,
    -- peer already informed the guild! Cancel our scheduled transmission to prevent reply storms.
    local pending = pendingBroadcasts[routeId]
    if pending then
        local diff = math.abs((pending.epoch - peerEpoch) % period)
        if diff > (period / 2) then diff = period - diff end
        if diff < 3000 or (pending.seen and seen >= (pending.seen - 120)) then
            if pending.timer then pending.timer:Cancel() end
            pendingBroadcasts[routeId] = nil
            lastBroadcast[routeId] = GetTime()
        end
    end

    local nowServer = GetServerTime()
    if (nowServer - seen) > MAX_SIGHTING_AGE then return end

    local recorded = self:RecordSighting(routeId, peerEpoch, seen, "guild", false, confidence)

    -- Symbiosis: if Polestar is running, update Polestar's cache too
    if recorded and _G.Polestar and _G.Polestar.Transit and _G.Polestar.Transit.Sighted then
        pcall(_G.Polestar.Transit.Sighted, routeId, { epoch = peerEpoch, seen = seen, source = "guild" })
    end
end

function TransitManager:RequestTransitSighting(idOrRouteId)
    if not IsInGuild() or not idOrRouteId then return end
    if not (GLF.SyncEngine and GLF.SyncEngine.QueueMessage) then return end

    -- Resolve service IDs (e.g. "boat-stormwind-auberdine") to their actual route IDs (e.g. "path-11616")
    local routeIds = {}
    local routes = GLF.Data and GLF.Data.TransitRoutes
    local services = GLF.Data and GLF.Data.TransitServices
    if routes and routes[idOrRouteId] then
        routeIds[1] = idOrRouteId
    elseif services and services[idOrRouteId] and services[idOrRouteId].routes then
        for _, part in ipairs(services[idOrRouteId].routes) do
            if part.route then
                table.insert(routeIds, part.route)
            end
        end
    else
        routeIds[1] = idOrRouteId
    end

    local now = GetTime()
    for _, routeId in ipairs(routeIds) do
        if not lastReqSent[routeId] or (now - lastReqSent[routeId] >= 60) then
            lastReqSent[routeId] = now
            local payload = GLF.SyncEngine:EncodeMap({ r = routeId })
            GLF.SyncEngine:QueueMessage("TRANSIT_REQ", payload, "GUILD", nil, "TR_REQ:" .. routeId)
        end
    end
end

function TransitManager:OnSyncTransitRequest(data, channel, sender)
    if not data or not data.r then return end
    if sender == GLF:GetPlayerShortName() then return end

    local routeId = tostring(data.r)
    local s = self:GetSighting(routeId)
    local routes = GLF.Data and GLF.Data.TransitRoutes
    local route = routes and routes[routeId]
    if not s or not s.epoch or not route or not route.period then return end

    local nowServer = GetServerTime()
    local age = nowServer - (s.seen or 0)
    -- Only respond if our sighting is reasonably fresh (< 45 min) to prevent propagating drifted epochs
    if age < 0 then age = 0 end
    if age > 2700 then return end

    -- Cooldown & pending check so a 50-player guild never causes a reply storm
    local now = GetTime()
    if pendingBroadcasts[routeId] then return end
    if lastBroadcast[routeId] and (now - lastBroadcast[routeId] < 60) then return end

    -- Freshness-weighted jitter on GUILD: freshest sighting fires first (~0.6-1.7s),
    -- and all other guildies hear it via OnSyncTransitSighting and cancel their pending timers (k = 1 echo suppression).
    local jitter = 0.5 + (age / 2700) * 2.5 + (math.random() * 1.2)
    local entry = {
        epoch = s.epoch,
        period = route.period,
        seen = s.seen or nowServer,
        confidence = s.confidence or 10,
    }
    entry.timer = C_Timer.NewTimer(jitter, function()
        pendingBroadcasts[routeId] = nil
        if not IsInGuild() then return end
        lastBroadcast[routeId] = GetTime()
        if GLF.SyncEngine and GLF.SyncEngine.QueueMessage then
            local payload = GLF.SyncEngine:EncodeMap({
                r = routeId,
                ep = math.floor(entry.epoch),
                p = math.floor(entry.period),
                ts = entry.seen,
                c = entry.confidence,
            })
            GLF.SyncEngine:QueueMessage("TRANSIT_SIGHT", payload, "GUILD", nil, "TR:" .. routeId)
        end
    end)
    pendingBroadcasts[routeId] = entry
end

-- Automatically requests fresh guild calibrations for any stored sighting older than 30 min (anti-drift on login / AFK return)
local lastStaleRefreshAt = 0
function TransitManager:RefreshStaleSightings()
    if not IsInGuild() then return end
    local now = GetTime()
    if (now - lastStaleRefreshAt) < 900 then return end -- At most once every 15 minutes
    lastStaleRefreshAt = now

    local tdb = self:EnsureDB()
    if not (tdb and tdb.sightings) then return end
    local nowServer = GetServerTime()
    local requested = 0
    for routeId, s in pairs(tdb.sightings) do
        local age = nowServer - (s.seen or 0)
        if age >= 1800 and age <= MAX_SIGHTING_AGE then
            self:RequestTransitSighting(routeId)
            requested = requested + 1
            if requested >= 4 then break end -- Cap burst to 4 stale routes per cycle
        end
    end
end

GLF:RegisterGameEvent("PLAYER_LOGIN", function()
    C_Timer.After(14, function()
        TransitManager:RefreshStaleSightings()
    end)
end)

function TransitManager:OnSyncSighting(payload, sender)
    if not payload or sender == GLF:GetPlayerShortName() then return end
    local routeId, epochStr, seenStr = string.match(payload, "^([^:]+):([%d%-]+):(%d+)$")
    if routeId and epochStr and seenStr then
        local epoch = tonumber(epochStr)
        local seen = tonumber(seenStr)
        local now = GetServerTime()
        if epoch and seen and (now - seen <= MAX_SIGHTING_AGE) then
            self:RecordSighting(routeId, epoch, seen, "guild", false)
        end
    end
end

-- ============================================================================
-- Schedule & Arrival Calculations
-- ============================================================================
function TransitManager:GetNextArrival(kind, id, side)
    side = side or "a"

    -- 1. If Polestar is running, query Polestar.Transit.NextArrival directly for non-tram transports
    if kind ~= "tram" and _G.Polestar and _G.Polestar.Transit and _G.Polestar.Transit.NextArrival then
        local ok, pArr, pDep, pTimed = pcall(_G.Polestar.Transit.NextArrival, kind, id, nil, side)
        if ok and pTimed and pArr ~= nil then
            local arrSec = math.max(0, math.floor(pArr + 0.5))
            local depSec = math.max(0, math.floor((pDep or pArr) + 0.5))
            return arrSec, depSec, true, nil
        end
    end

    -- 2. Pure standalone schedule computation using GLF.Data
    -- Note: timedFrom() already evaluates at (now + pre), so we do NOT add pre a second time!
    -- When already inside Deeprun Tram (instance 369), pre = 0 so a docked tram shows 0s (Beszállás!).
    local services = GLF.Data and GLF.Data.TransitServices
    local s = services and services[id]
    if s then
        local preOverride = nil
        if kind == "tram" and UnitPosition then
            local okPos, _, _, _, instId = pcall(UnitPosition, "player")
            if okPos and instId == 369 then
                preOverride = 0
            end
        end
        local nowMs = GetServerTimeMs()
        local d, a, r, bestRouteId = soonest(s, side, nowMs, 0, preOverride)
        if d then
            local arrSec = math.max(0, math.floor((a / 1000) + 0.5))
            local depSec = math.max(0, math.floor((d / 1000) + 0.5))
            return arrSec, depSec, true, bestRouteId
        end
    end

    -- Fallback: Untimed static average expectation
    local avgWait = (s and s.wait and s.wait[side]) or 68
    return avgWait, avgWait + 15, false, nil
end

function TransitManager:GetNextDeparture(kind, id, side)
    local arrIn, depIn, isTimed = self:GetNextArrival(kind, id, side)
    local services = GLF.Data and GLF.Data.TransitServices
    local srv = services and services[id]
    local rideSec = (srv and srv.ride and srv.ride[side or "a"]) or 74
    return depIn or arrIn or 60, rideSec, isTimed
end

function TransitManager:GetCaption(kind, id, side)
    local L = GLF.L or {}
    local arrIn, depIn, isTimed = self:GetNextArrival(kind, id, side)
    if arrIn == 0 then
        return string.format(L["TRAVEL_BOARDING_FMT"] or "Boarding! Departs in: %s", FormatTime(depIn or 15))
    else
        return string.format(L["TRAVEL_ARRIVES_IN_FMT"] or "Arrives in: %s", FormatTime(arrIn or 60))
    end
end

-- ============================================================================
-- Live Travel Loop (HUD Controller & Ride Observer)
-- ============================================================================
function TransitManager:UpdateTransitLoop()
    if InCombatLockdown and InCombatLockdown() then
        self.lastPos = nil
        return
    end

    -- 1. If player is on Taxi (flight master), FlightTracker handles HUD
    local C = GLF.Compat
    local onTaxi = (C and C.IsOnTaxi and C.IsOnTaxi()) or (UnitOnTaxi and UnitOnTaxi("player"))
    if onTaxi then
        return
    end

    -- Keep arrival notice visible without being replaced by platform wait
    if self.lastArrivalExpiry then
        if GetTime() < self.lastArrivalExpiry then
            return
        end
        self.lastArrivalExpiry = nil
    end

    -- 2. Check if player is riding a transport (Deeprun Tram, Boat, Zeppelin)
    local isRiding = self:CheckPlayerRide()
    if isRiding or self.wasRidingBoat then
        return
    end

    -- 3. Check if player is waiting near a platform or dock
    local isWaiting = self:CheckPlatformWait()
    if isWaiting then
        return
    end

    -- 4. Neither riding nor waiting near dock: hide transit HUD if active
    if GLF.UI and GLF.UI.IsTravelHUDActive and GLF.UI:IsTravelHUDActive("transit") then
        GLF.UI:HideTravelHUD()
    end
end

local function GetPlayerSpeed(ux, uy, uz, uinst)
    local now = GetTime()
    TransitManager.lastPos = TransitManager.lastPos or {}
    if TransitManager.lastPos.inst ~= uinst then
        TransitManager.lastPos = { x = ux, y = uy, z = uz, inst = uinst, time = now }
        return 0
    end
    local dt = now - (TransitManager.lastPos.time or now)
    if dt < 0.25 then
        return TransitManager.lastSpeed or 0
    end
    local dx = ux - TransitManager.lastPos.x
    local dy = uy - TransitManager.lastPos.y
    local dz = (uz and TransitManager.lastPos.z) and (uz - TransitManager.lastPos.z) or 0
    local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
    local speed = dist / dt
    TransitManager.lastPos = { x = ux, y = uy, z = uz, inst = uinst, time = now }
    TransitManager.lastSpeed = speed
    return speed
end

local function isSecret(v)
    return v ~= nil and issecretvalue ~= nil and issecretvalue(v) and true or false
end

local function GetPlayerOwnSpeed()
    if InCombatLockdown and InCombatLockdown() then return 0 end
    if not GetUnitSpeed then return 0 end
    local ok, s = pcall(GetUnitSpeed, "player")
    if not ok or not s or isSecret(s) then return 0 end
    if type(s) ~= "number" then return 0 end
    return s
end

local function FindDockByName(name)
    if not name or not docks then return nil end
    local lowerName = string.lower(name)
    for _, d in ipairs(docks) do
        if string.lower(d.stationName) == lowerName or string.find(string.lower(d.stationName), lowerName, 1, true) then
            return d
        end
    end
    return nil
end

local function FindDockForService(serviceId, destName)
    if not docks then return nil end
    local lowerDest = destName and string.lower(destName)
    if serviceId and lowerDest then
        for _, d in ipairs(docks) do
            if d.serviceId == serviceId and (string.lower(d.stationName) == lowerDest or string.find(string.lower(d.stationName), lowerDest, 1, true)) then
                return d
            end
        end
    end
    if serviceId then
        for _, d in ipairs(docks) do
            if d.serviceId == serviceId and (lowerDest == nil or string.find(string.lower(d.destinationName), lowerDest, 1, true)) then
                return d
            end
        end
    end
    return FindDockByName(destName)
end

local function GetServiceDestination(srv, part, route, uinst, ux, uy)
    local defDest = (GLF.L and GLF.L["TRAVEL_DESTINATION_DEFAULT"]) or "Destination"
    if not srv or not route or not route.stops then return defDest, nil end
    local numStops = #route.stops
    if numStops == 0 then return defDest, nil end

    local bestStop = nil
    local bestDistSq = -1
    local bestStopIdx = nil

    for i, stop in ipairs(route.stops) do
        local sInst = stop[3]
        local sX = stop[4]
        local sY = stop[5]
        if sInst ~= uinst then
            bestStop = stop
            bestStopIdx = i
            break
        elseif sX and sY and ux and uy then
            local dSq = (ux - sX)^2 + (uy - sY)^2
            if dSq > bestDistSq then
                bestDistSq = dSq
                bestStop = stop
                bestStopIdx = i
            end
        end
    end

    if not bestStop then
        bestStop = route.stops[1]
        bestStopIdx = 1
    end

    local destName = nil
    if route.stopNames and route.stopNames[bestStopIdx] then
        destName = route.stopNames[bestStopIdx]
    elseif srv.ends then
        if part and part.a then
            for _, idx in ipairs(part.a) do
                if idx == bestStopIdx then destName = srv.ends[1] break end
            end
        end
        if not destName and part and part.b then
            for _, idx in ipairs(part.b) do
                if idx == bestStopIdx then destName = srv.ends[2] break end
            end
        end
        if not destName then
            destName = srv.ends[2] or srv.ends[1]
        end
    end

    return destName or defDest, bestStop
end

function TransitManager:CheckTramRide(ux, uy, uz)
    local worldSpeed = GetPlayerSpeed(ux, uy, uz, 369)
    local ownSpeed = GetPlayerOwnSpeed()

    -- Tram moves at ~33.5 yd/s. Foot/mount running in tunnel is 7-14 yd/s.
    local isMovingOnFoot = (ownSpeed > 0 and math.abs(worldSpeed - ownSpeed) < 1.5 and worldSpeed < 16.0)
    local isTramSpeed = (worldSpeed >= 18.0) or (ownSpeed == 0 and worldSpeed >= 8.0)

    if uy > 75 and uy < 2435 and isTramSpeed and not isMovingOnFoot then
        self.tramRideStreak = (self.tramRideStreak or 0) + 1
        local lastUy = self.lastTramWy or uy
        self.lastTramWy = uy

        -- Polestar TravelData verified for instance 369:
        -- Stormwind platform is at uy ≈ 2510.5 (north end), Ironforge platform is at uy ≈ 28.2 (south end)!
        if not self.tramDirection then
            if (uy - lastUy < -3) or (lastUy > 2000) then
                self.tramDirection = "Ironforge"
            elseif (uy - lastUy > 3) or (lastUy < 500) then
                self.tramDirection = "Stormwind"
            else
                self.tramDirection = (uy >= 1250) and "Ironforge" or "Stormwind"
            end
        end

        local goingToIF = (self.tramDirection == "Ironforge")
        local destName = self.tramDirection

        local trackLength = 2482.3 -- 2510.5 - 28.2
        local progress, remainingSec
        if goingToIF then
            progress = math.min(1.0, math.max(0.0, (2510.5 - uy) / trackLength))
            remainingSec = math.max(1, math.floor((1.0 - progress) * 73.6))
        else
            progress = math.min(1.0, math.max(0.0, (uy - 28.2) / trackLength))
            remainingSec = math.max(1, math.floor((1.0 - progress) * 73.6))
        end

        if not self.hasTimedCurrentRide and progress > 0.05 and progress < 0.95 then
            self.hasTimedCurrentRide = true
            -- Track 1 (tram-176080) sits at x ≈ 4.6; Track 2 (tram-176082) sits at x ≈ -45.4
            local L = GLF.L or {}
            local isTrack1 = (ux >= -20)
            local trackRouteId = isTrack1 and "tram-176080" or "tram-176082"
            local trackLabel = isTrack1 and (L["TRAVEL_TRACK_1"] or " [Track 1]") or (L["TRAVEL_TRACK_2"] or " [Track 2]")
            trackLabel = string.gsub(trackLabel, "^%s*%[?(.-)%]?$", "%1")
            local basePhase
            if isTrack1 then
                -- tram-176080: 0..58633 = IF(28.2)->SW(2510.5), 71667..130300 = SW(2510.5)->IF(28.2)
                basePhase = goingToIF and (71667 + progress * 58633) or (progress * 58633)
            else
                -- tram-176082: 433..59067 = SW(2492.8)->IF(9.8), 71167..129800 = IF(9.8)->SW(2492.8)
                basePhase = goingToIF and (433 + progress * 58634) or (71167 + progress * 58633)
            end
            local calEpoch = (GetServerTimeMs() - math.floor(basePhase + 0.5)) % 143333
            local nowSec = GetServerTime()
            self:RecordSighting(trackRouteId, calEpoch, nowSec, "you", true, 10)
            -- Both Deeprun Tram cars share the same server-start epoch (180 deg opposite phase in stops),
            -- so seed the sister track at lower confidence (5) if it has no direct high-confidence sighting yet.
            local sisterRouteId = isTrack1 and "tram-176082" or "tram-176080"
            local tdb = self:EnsureDB()
            local existingSister = tdb and tdb.sightings and tdb.sightings[sisterRouteId]
            if not existingSister or (existingSister.confidence or 0) < 8 or (nowSec - (existingSister.seen or 0)) > 1800 then
                self:RecordSighting(sisterRouteId, calEpoch, nowSec, "you", false, 5)
            end
            if _G.Polestar and _G.Polestar.Transit and _G.Polestar.Transit.Sighted then
                pcall(_G.Polestar.Transit.Sighted, trackRouteId, { epoch = calEpoch, seen = nowSec, source = "you" })
            end
            GLF:Print("|cff38D975[Travel]|r " .. string.format(L["TRAVEL_TRAM_CALIBRATED_FMT"] or "Deeprun Tram (%s) timetable calibrated!", trackLabel))
        end

        if self.tramRideStreak >= 2 then
            if GLF.UI then
                local hudFn = GLF.UI.UpdateTravelHUD or GLF.UI.ShowTravelHUD
                hudFn(GLF.UI, {
                    kind = "tram",
                    title = string.format("Deeprun Tram -> %s", destName),
                    remainingSec = remainingSec,
                    totalDuration = 74,
                    progress = progress,
                    isRiding = true,
                    isWait = false,
                    isBoarding = false,
                })
            end
            self.wasRidingTram = {
                dest = destName,
                startTime = self.tramStartTime or GetServerTime(),
            }
            self.tramStartTime = self.tramStartTime or GetServerTime()
        end
        return true
    elseif self.wasRidingTram then
        local tramInfo = self.wasRidingTram
        self.wasRidingTram = nil
        self.tramRideStreak = 0
        self.tramStartTime = nil
        self.tramDirection = nil
        self.lastTramWy = nil
        self.hasTimedCurrentRide = nil

        local rideDuration = GetServerTime() - (tramInfo.startTime or GetServerTime())
        local arrivedAt = (uy < 500) and "Ironforge" or "Stormwind"
        local expectedDest = tramInfo.dest or arrivedAt

        -- True arrival requires riding for at least 15s and reaching the expected station end
        local isTrueArrival = (rideDuration >= 15) and (arrivedAt == expectedDest)

        if isTrueArrival then
            local L = GLF.L or {}
            if GLF.UI and GLF.UI.ShowTravelHUD then
                GLF.UI:ShowTravelHUD({
                    kind = "tram",
                    title = string.format(L["TRAVEL_ARRIVAL_TITLE_FMT"] or "%s: Arrived at %s!", L["TRAVEL_KIND_DEEPRUN_TRAM"] or "Deeprun Tram", arrivedAt),
                    remainingSec = 0,
                    totalDuration = 74,
                    progress = 1.0,
                    isRiding = false,
                    isArrived = true,
                })
            end
            return true
        else
            if GLF.UI and GLF.UI.HideTravelHUD then
                GLF.UI:HideTravelHUD()
            end
            return false
        end
    else
        self.tramDirection = nil
        self.lastTramWy = uy
        self.hasTimedCurrentRide = nil
        self.tramRideStreak = 0
        self.tramStartTime = nil
        return false
    end
end

function TransitManager:CheckPlayerRide()
    if InCombatLockdown and InCombatLockdown() then
        return false
    end

    local C = GLF.Compat
    local onTaxi = (C and C.IsOnTaxi and C.IsOnTaxi()) or (UnitOnTaxi and UnitOnTaxi("player"))
    if onTaxi then
        return false
    end

    local nowServer = GetServerTime()

    -- 1. UnitPosition player coordinates check
    local ux, uy, uz, uinst
    if UnitPosition then
        local ok, x, y, z, inst = pcall(UnitPosition, "player")
        if ok and x and y then
            ux, uy, uz, uinst = x, y, z, inst
        end
    end

    if not ux or not uy or uinst == nil or isSecret(ux) or isSecret(uy) or isSecret(uz) then
        return false
    end

    -- 2. Deeprun Tram (Map 369)
    if uinst == 369 then
        return self:CheckTramRide(ux, uy, uz)
    end

    -- 3. Boats, Zeppelins & Airships in Open World
    -- Swimming or falling is never transport riding
    if (IsSwimming and IsSwimming()) or (IsFalling and IsFalling()) then
        self.transportRideStreak = 0
        return false
    end

    local isPolestarCarried = false
    if _G.Polestar and _G.Polestar.Transit and _G.Polestar.Transit.Carried then
        local ok, c = pcall(_G.Polestar.Transit.Carried)
        if ok and c then isPolestarCarried = true end
    end

    local worldSpeed = GetPlayerSpeed(ux, uy, uz, uinst)
    local ownSpeed = GetPlayerOwnSpeed()

    -- Reject movement under own power (walking, running, mounted)
    local isMovingOnFoot = false
    if ownSpeed and not isSecret(ownSpeed) and type(ownSpeed) == "number" and ownSpeed > 0 then
        if worldSpeed and not isSecret(worldSpeed) and type(worldSpeed) == "number" then
            isMovingOnFoot = (worldSpeed <= ownSpeed + 2.5)
        end
    end

    -- Destination proximity & approach detection
    local distToDest = math.huge
    if self.wasRidingBoat and self.wasRidingBoat.destX and self.wasRidingBoat.destY and self.wasRidingBoat.destInstance == uinst then
        distToDest = math.sqrt((ux - self.wasRidingBoat.destX)^2 + (uy - self.wasRidingBoat.destY)^2)
    end
    local isApproachingDest = (distToDest <= 250)

    -- Case 1: Boat has docked at destination pier and stopped / decelerated (< 8.0 yd/s within 120 yd)
    if self.wasRidingBoat and (distToDest <= 120) and (worldSpeed < 8.0) then
        local ride = self.wasRidingBoat
        self:ResetRideCalibration(ride.routeId or ride.serviceId)
        self.wasRidingBoat = nil
        self.transportRideStreak = 0
        self.rideStartTime = nil

        local L = GLF.L or {}
        local dest = ride.dest or (L["TRAVEL_DOCK_DEFAULT"] or "Dock")
        local kind = ride.kind or "boat"
        local kindLabel = (kind == "zeppelin") and (L["TRAVEL_KIND_ZEPPELIN"] or "Zeppelin") or ((kind == "airship") and (L["TRAVEL_KIND_AIRSHIP"] or "Airship") or (L["TRAVEL_KIND_BOAT"] or "Boat"))
        if GLF.UI and GLF.UI.ShowTravelHUD then
            GLF.UI:ShowTravelHUD({
                kind = kind,
                title = string.format(L["TRAVEL_ARRIVAL_TITLE_FMT"] or "%s: Arrived at %s!", kindLabel, dest),
                remainingSec = 0,
                totalDuration = 60,
                progress = 1.0,
                isRiding = false,
                isArrived = true,
            })
        end
        self.lastArrivalExpiry = GetTime() + 10 -- 10s arrival banner
        self.arrivalCooldownUntil = GetTime() + 90 -- 90s suppression of platform wait
        self.justArrivedStation = dest
        return true
    end

    -- Case 2: Approaching dock right next to pier while decelerating
    -- Never override an active calibrated schedule with a bogus distToDest / 3.0 estimate!
    if self.wasRidingBoat and (distToDest <= 140) and (worldSpeed < 5.0) and (worldSpeed >= 0.5) then
        local ride = self.wasRidingBoat
        local hasCalibrated = ride.routeId and self:GetSighting(ride.routeId) ~= nil
        if not hasCalibrated then
            local L = GLF.L or {}
            local dest = ride.dest or (L["TRAVEL_DOCK_DEFAULT"] or "Dock")
            local kind = ride.kind or "boat"
            local kindLabel = (kind == "zeppelin") and (L["TRAVEL_KIND_ZEPPELIN"] or "Zeppelin") or ((kind == "airship") and (L["TRAVEL_KIND_AIRSHIP"] or "Airship") or (L["TRAVEL_KIND_BOAT"] or "Boat"))
            if (not GLF.db or not GLF.db.settings or GLF.db.settings.enableFlightHUD ~= false) and GLF.UI and GLF.UI.UpdateTravelHUD then
                GLF.UI:UpdateTravelHUD({
                    kind = kind,
                    title = string.format("%s -> %s", kindLabel, dest),
                    caption = L["TRAVEL_DOCKING_HUD"] or "Docking...",
                    progress = 0.96,
                    isRiding = true,
                    isDocking = true,
                    isCalibrating = false,
                    isWait = false,
                    isBoarding = false,
                })
            end
            return true
        end
    end

    -- Transports move at 12-18 yd/s:
    -- Standing still on transport: ownSpeed == 0, worldSpeed >= 9.0 (or >= 1.5 if approaching)
    -- Moving on transport deck: worldSpeed >= 18.0 or (worldSpeed >= 9.0 and not isMovingOnFoot)
    local minRequiredSpeed = isApproachingDest and 1.5 or 9.0
    local isMovingOnTransport = (worldSpeed >= minRequiredSpeed and not isMovingOnFoot) or isPolestarCarried

    if isMovingOnTransport or self.wasRidingBoat then
        self.transportRideStreak = (self.transportRideStreak or 0) + 1
        self.rideStartTime = self.rideStartTime or nowServer
    else
        self.transportRideStreak = 0
    end

    if (isMovingOnTransport or self.wasRidingBoat) and (self.transportRideStreak >= 4 or self.wasRidingBoat) then
        -- 3a. If Polestar reports active ride while being carried, query it
        local handledByPolestar = false
        if _G.Polestar and _G.Polestar.Transit and _G.Polestar.Transit.Riding then
            local pNow = (_G.Polestar.Transit.Now and _G.Polestar.Transit.Now()) or nowServer
            local ok, pRide = pcall(_G.Polestar.Transit.Riding, pNow)
            if ok and type(pRide) == "table" and pRide.dock and pRide.arriveIn and pRide.arriveIn > 0 then
                -- If we already have a locked destination, and Polestar switches to reporting a DIFFERENT destination,
                -- that means Polestar has switched to the return leg because we docked! Trigger arrival!
                if self.wasRidingBoat and self.wasRidingBoat.dest and (pRide.dock ~= self.wasRidingBoat.dest) then
                    local ride = self.wasRidingBoat
                    self:ResetRideCalibration(ride.serviceId)
                    self.wasRidingBoat = nil
                    self.transportRideStreak = 0
                    self.rideStartTime = nil
                    local L = GLF.L or {}
                    local dest = ride.dest or (L["TRAVEL_DOCK_DEFAULT"] or "Dock")
                    local kind = ride.kind or "boat"
                    local kindLabel = (kind == "zeppelin") and (L["TRAVEL_KIND_ZEPPELIN"] or "Zeppelin") or ((kind == "airship") and (L["TRAVEL_KIND_AIRSHIP"] or "Airship") or (L["TRAVEL_KIND_BOAT"] or "Boat"))
                    if GLF.UI and GLF.UI.ShowTravelHUD then
                        GLF.UI:ShowTravelHUD({
                            kind = kind,
                            title = string.format(L["TRAVEL_ARRIVAL_TITLE_FMT"] or "%s: Arrived at %s!", kindLabel, dest),
                            remainingSec = 0,
                            totalDuration = 60,
                            progress = 1.0,
                            isRiding = false,
                            isArrived = true,
                        })
                    end
                    self.lastArrivalExpiry = GetTime() + 10
                    self.arrivalCooldownUntil = GetTime() + 45
                    return true
                end

                -- Lock destination once voyage starts
                local L = GLF.L or {}
                local destName = (self.wasRidingBoat and self.wasRidingBoat.dest) or pRide.dock
                local destDock = FindDockForService(pRide.route or (self.wasRidingBoat and self.wasRidingBoat.serviceId), destName)
                local kindName = (pRide.kind == "tram") and (L["TRAVEL_KIND_DEEPRUN_TRAM"] or "Deeprun Tram") or ((pRide.kind == "zeppelin") and (L["TRAVEL_KIND_ZEPPELIN"] or "Zeppelin") or (L["TRAVEL_KIND_BOAT"] or "Boat"))
                local totalLeg = (pRide.kind == "tram") and 74 or 180
                local remSec = math.max(1, math.floor(pRide.arriveIn + 0.5))
                local prog = math.min(1.0, math.max(0.0, 1.0 - (remSec / totalLeg)))
                if (not GLF.db or not GLF.db.settings or GLF.db.settings.enableFlightHUD ~= false) and GLF.UI and GLF.UI.UpdateTravelHUD then
                    GLF.UI:UpdateTravelHUD({
                        kind = pRide.kind or "boat",
                        title = string.format("%s -> %s", kindName, destName),
                        remainingSec = remSec,
                        totalDuration = totalLeg,
                        progress = prog,
                        isRiding = true,
                        isWait = false,
                        isBoarding = false,
                    })
                end
                self.wasRidingBoat = {
                    kind = pRide.kind,
                    serviceId = (self.wasRidingBoat and self.wasRidingBoat.serviceId) or pRide.route,
                    dest = destName,
                    destInstance = destDock and destDock.continent,
                    destX = destDock and destDock.wx,
                    destY = destDock and destDock.wy,
                    startInstance = (self.wasRidingBoat and self.wasRidingBoat.startInstance) or uinst,
                    startTime = (self.wasRidingBoat and self.wasRidingBoat.startTime) or self.rideStartTime or nowServer,
                }
                handledByPolestar = true
            end
        end

        if handledByPolestar then
            return true
        end

        -- 3b. Standalone GPS Ride Tracker using TransitRoutes & TransitServices
        local routes = GLF.Data and GLF.Data.TransitRoutes
        local services = GLF.Data and GLF.Data.TransitServices
        if routes and services then
            local nowMs = GetServerTimeMs()
            self.rideSamples = self.rideSamples or {}
            local matchedRouteId = nil
            local matchedServiceId = nil
            local matchedService = nil
            local matchedPart = nil

            for sId, srv in pairs(services) do
                if srv.kind ~= "tram" and srv.kind ~= "lift" and srv.routes then
                    for _, part in ipairs(srv.routes) do
                        local rId = part.route
                        local route = routes[rId]
                        if route and route.frames and route.period then
                            local foundPhases = {}
                            phases(route, uinst, ux, uy, uz, foundPhases)
                            if #foundPhases > 0 then
                                matchedRouteId = rId
                                matchedServiceId = sId
                                matchedService = srv
                                matchedPart = part

                                self.rideSamples[rId] = self.rideSamples[rId] or {}
                                local sList = self.rideSamples[rId]
                                sList[#sList + 1] = { now = nowMs, phases = foundPhases }
                                if #sList > 60 then
                                    table.remove(sList, 1)
                                end

                                -- Attempt multi-sample consensus fit as soon as needSamples reached, then every 3 samples
                                local needSamples = (route.fit and route.fit.samples) or 8
                                if (#sList >= needSamples) and (#sList % 3 == 0 or #sList == needSamples) and not (self.timedRides and self.timedRides[rId]) then
                                    local bestEpoch, support = fitEpoch(route, sList)
                                    if bestEpoch then
                                        self.timedRides = self.timedRides or {}
                                        self.timedRides[rId] = true
                                        self:RecordSighting(rId, bestEpoch, nowServer, "you", true, support)
                                        self:RecordSighting(sId, bestEpoch, nowServer, "you", true, support)
                                        if _G.Polestar and _G.Polestar.Transit and _G.Polestar.Transit.Sighted then
                                            pcall(_G.Polestar.Transit.Sighted, rId, { epoch = bestEpoch, seen = nowServer, source = "you" })
                                        end
                                        local L = GLF.L or {}
                                        local kindLabel = (srv.kind == "zeppelin") and (L["TRAVEL_KIND_ZEPPELIN"] or "Zeppelin") or ((srv.kind == "airship") and (L["TRAVEL_KIND_AIRSHIP"] or "Airship") or (L["TRAVEL_KIND_BOAT"] or "Boat"))
                                        GLF:Print("|cff38D975[Travel]|r " .. string.format(L["TRAVEL_RIDE_CALIBRATED_FMT"] or "%s timetable calibrated and synced! (%d samples)", kindLabel, support))
                                    end
                                end
                                break
                            end
                        end
                    end
                end
                if matchedRouteId then break end
            end

            if matchedRouteId and matchedService and matchedPart then
                local L = GLF.L or {}
                local route = routes[matchedRouteId]
                local s = self:GetSighting(matchedRouteId)
                local kindLabel = (matchedService.kind == "zeppelin") and (L["TRAVEL_KIND_ZEPPELIN"] or "Zeppelin") or ((matchedService.kind == "airship") and (L["TRAVEL_KIND_AIRSHIP"] or "Airship") or (L["TRAVEL_KIND_BOAT"] or "Boat"))
                local destName, arriveInSec, legDuration, progress, destStop

                if s and s.epoch then
                    local curPhase = (nowMs - s.epoch) % route.period
                    destName, arriveInSec, legDuration, progress, destStop = CalculateTransitProgress(matchedService, matchedPart, route, curPhase)
                    -- Preserve locked destination ONLY if it was locked from a calibrated phase
                    if self.wasRidingBoat and self.wasRidingBoat.destLocked and self.wasRidingBoat.dest then
                        destName = self.wasRidingBoat.dest
                    end
                    if destName and arriveInSec and arriveInSec > 0 then
                        if (not GLF.db or not GLF.db.settings or GLF.db.settings.enableFlightHUD ~= false) and GLF.UI and GLF.UI.UpdateTravelHUD then
                            GLF.UI:UpdateTravelHUD({
                                kind = matchedService.kind or "boat",
                                title = string.format("%s -> %s", kindLabel, destName),
                                remainingSec = arriveInSec,
                                totalDuration = legDuration or 120,
                                progress = progress,
                                isRiding = true,
                                isWait = false,
                                isBoarding = false,
                            })
                        end
                        self.wasRidingBoat = {
                            kind = matchedService.kind,
                            serviceId = matchedServiceId,
                            routeId = matchedRouteId,
                            dest = destName,
                            destLocked = true,
                            destInstance = destStop and destStop[3],
                            destX = destStop and destStop[4],
                            destY = destStop and destStop[5],
                            startInstance = (self.wasRidingBoat and self.wasRidingBoat.startInstance) or uinst,
                            startTime = (self.wasRidingBoat and self.wasRidingBoat.startTime) or self.rideStartTime or nowServer,
                        }
                        return true
                    end
                else
                    -- Sampling in progress (destination is only a tentative estimate until phase is calibrated)
                    destName, destStop = GetServiceDestination(matchedService, matchedPart, route, uinst, ux, uy)
                    if self.wasRidingBoat and self.wasRidingBoat.destLocked and self.wasRidingBoat.dest then
                        destName = self.wasRidingBoat.dest
                    end
                    local sList = self.rideSamples[matchedRouteId] or {}
                    local samplesCount = #sList
                    local needSamples = (route.fit and route.fit.samples) or 8
                    if (not GLF.db or not GLF.db.settings or GLF.db.settings.enableFlightHUD ~= false) and GLF.UI and GLF.UI.UpdateTravelHUD then
                        GLF.UI:UpdateTravelHUD({
                            kind = matchedService.kind or "boat",
                            title = string.format("%s -> %s", kindLabel, destName),
                            caption = string.format(L["TRAVEL_CALIBRATING_SAMPLES_FMT"] or "Calibrating... (%d/%d)", samplesCount, needSamples),
                            progress = math.min(0.85, samplesCount / needSamples),
                            isRiding = true,
                            isCalibrating = true,
                            isDocking = false,
                            isWait = false,
                            isBoarding = false,
                        })
                    end
                    self.wasRidingBoat = {
                        kind = matchedService.kind,
                        serviceId = matchedServiceId,
                        routeId = matchedRouteId,
                        dest = destName,
                        destLocked = false,
                        destInstance = destStop and destStop[3],
                        destX = destStop and destStop[4],
                        destY = destStop and destStop[5],
                        startInstance = (self.wasRidingBoat and self.wasRidingBoat.startInstance) or uinst,
                        startTime = (self.wasRidingBoat and self.wasRidingBoat.startTime) or self.rideStartTime or nowServer,
                    }
                    return true
                end
            end
        end
    end

    -- 4. Check if transport ride has ended (Arrival Verification)
    if self.wasRidingBoat then
        local ride = self.wasRidingBoat
        local rideStartTime = ride.startTime or self.rideStartTime or nowServer
        local rideDuration = nowServer - rideStartTime
        local isTrueArrival = false

        -- Must have ridden for at least 10 seconds or arrived at destination dock
        local distToDest = math.huge
        if ride.destX and ride.destY and ride.destInstance == uinst then
            distToDest = math.sqrt((ux - ride.destX)^2 + (uy - ride.destY)^2)
        end

        if (distToDest <= 180) then
            isTrueArrival = true
        elseif (rideDuration >= 10) then
            if ride.destInstance ~= nil and uinst == ride.destInstance then
                if distToDest <= 350 or ride.destX == nil then
                    isTrueArrival = true
                end
            elseif ride.startInstance ~= nil and ride.destInstance ~= nil and ride.startInstance ~= ride.destInstance and uinst == ride.destInstance then
                isTrueArrival = true
            end
        end

        if isTrueArrival then
            self:ResetRideCalibration(ride.serviceId)
            self.wasRidingBoat = nil
            self.transportRideStreak = 0
            self.rideStartTime = nil

            local L = GLF.L or {}
            local dest = ride.dest or (L["TRAVEL_DOCK_DEFAULT"] or "Dock")
            local kind = ride.kind or "boat"
            local kindLabel = (kind == "zeppelin") and (L["TRAVEL_KIND_ZEPPELIN"] or "Zeppelin") or ((kind == "airship") and (L["TRAVEL_KIND_AIRSHIP"] or "Airship") or (L["TRAVEL_KIND_BOAT"] or "Boat"))
            if GLF.UI and GLF.UI.ShowTravelHUD then
                GLF.UI:ShowTravelHUD({
                    kind = kind,
                    title = string.format(L["TRAVEL_ARRIVAL_TITLE_FMT"] or "%s: Arrived at %s!", kindLabel, dest),
                    remainingSec = 0,
                    totalDuration = 60,
                    progress = 1.0,
                    isRiding = false,
                    isArrived = true,
                })
            end
            self.lastArrivalExpiry = GetTime() + 10
            self.arrivalCooldownUntil = GetTime() + 90
            self.justArrivedStation = dest
            return true
        else
            -- If player fell off into water, or stopped moving away from any dock, cancel false ride
            if (IsSwimming and IsSwimming()) or (IsFalling and IsFalling()) then
                self:ResetRideCalibration(ride and ride.serviceId)
                self.wasRidingBoat = nil
                self.transportRideStreak = 0
                self.idleRideTicks = 0
                self.rideStartTime = nil
                if GLF.UI and GLF.UI.HideTravelHUD then
                    GLF.UI:HideTravelHUD()
                end
                return false
            end

            if worldSpeed < 2.0 and not isApproachingDest then
                self.idleRideTicks = (self.idleRideTicks or 0) + 1
                if self.idleRideTicks >= 6 then
                    self:ResetRideCalibration(ride and ride.serviceId)
                    self.wasRidingBoat = nil
                    self.transportRideStreak = 0
                    self.idleRideTicks = 0
                    self.rideStartTime = nil
                    if GLF.UI and GLF.UI.HideTravelHUD then
                        GLF.UI:HideTravelHUD()
                    end
                    return false
                end
            else
                self.idleRideTicks = 0
            end

            -- Still on transport, do NOT drop ride or switch to platform wait!
            return true
        end
    end

    return false
end

function TransitManager:CheckPlatformWait()
    -- 1. If currently riding a boat or during arrival banner, never show platform wait
    if self.wasRidingBoat or (self.lastArrivalExpiry and GetTime() < self.lastArrivalExpiry) then
        return false
    end

    -- 2. If player just arrived at this dock, suppress platform wait while disembarking
    if self.arrivalCooldownUntil and (GetTime() < self.arrivalCooldownUntil) then
        return false
    end

    local dockList = self:GetDocksAtPlayer(38)
    if not dockList or #dockList == 0 then
        if self.lastDockAlert and next(self.lastDockAlert) then
            for k in pairs(self.lastDockAlert) do
                self.lastDockAlert[k] = nil
            end
        end
        self.justArrivedStation = nil
        return false
    end

    -- Opportunistically refresh any >= 30m stale sightings when approaching a dock
    self:RefreshStaleSightings()

    local L = GLF.L or {}
    local barItems = {}
    local nowTime = GetTime()

    for _, dock in ipairs(dockList) do
        local skipJustArrived = (#dockList == 1) and self.justArrivedStation and dock.stationName
            and (string.lower(self.justArrivedStation) == string.lower(dock.stationName))
        if not skipJustArrived then
            local arrIn, depIn, isTimed, bestRouteId = self:GetNextArrival(dock.kind, dock.serviceId, dock.side)
            local maxShowWait = (dock.kind == "tram") and 80 or 50
            local withinShowWindow = dock.isPierZone or (isTimed and (arrIn == 0 or (arrIn and arrIn <= maxShowWait)))
            if withinShowWindow and isTimed then
                local kindName = (dock.kind == "tram") and (L["TRAVEL_KIND_DEEPRUN_TRAM"] or "Deeprun Tram")
                    or ((dock.kind == "zeppelin") and (L["TRAVEL_KIND_ZEPPELIN"] or "Zeppelin")
                    or ((dock.kind == "airship") and (L["TRAVEL_KIND_AIRSHIP"] or "Airship") or (L["TRAVEL_KIND_BOAT"] or "Boat")))
                local destName = dock.destinationName or (L["TRAVEL_DESTINATION_DEFAULT"] or "Destination")
                local trackLabel = ""
                if dock.kind == "tram" then
                    if bestRouteId == "tram-176080" then
                        trackLabel = L["TRAVEL_TRACK_1_PAREN"] or " (Track 1)"
                    elseif bestRouteId == "tram-176082" then
                        trackLabel = L["TRAVEL_TRACK_2_PAREN"] or " (Track 2)"
                    end
                end

                local isBoarding = (arrIn == 0)
                local remainingSec = isBoarding and (depIn or 13) or (arrIn or 45)
                local defaultWait = (dock.kind == "tram") and 59 or (dock.waitSec or 134)
                local totalWait = isBoarding and math.max(remainingSec, (dock.kind == "tram" and 13 or 60)) or math.max(remainingSec, defaultWait)
                local caption = isBoarding
                    and string.format(L["TRAVEL_BOARDING_FMT"] or "Boarding! Departs in: %s", FormatTime(remainingSec))
                    or string.format(L["TRAVEL_ARRIVES_IN_FMT"] or "Arrives in: %s", FormatTime(remainingSec))

                local subPillText, subPillBorder = nil, nil
                if dock.kind == "tram" and (not GLF.db or not GLF.db.settings or GLF.db.settings.tramPlatformPill ~= false) and UnitPosition then
                    local okP, px, _, _, pInst = pcall(UnitPosition, "player")
                    if okP and pInst == 369 and px then
                        local myTrack = (px >= -20.4) and 1 or 2
                        local nextTrack = (bestRouteId == "tram-176080") and 1 or ((bestRouteId == "tram-176082") and 2 or nil)
                        local stName = dock.stationName or ((dock.side == "a") and "Stormwind" or "Ironforge")
                        if not nextTrack or myTrack == nextTrack then
                            subPillText = string.format("|cff38D975" .. (L["TRAVEL_TRAM_PLATFORM_OK_FMT"] or "You are at Track %d (%s -> %s)") .. "|r", myTrack, stName, destName)
                            subPillBorder = { 0.22, 0.92, 0.52, 0.80 }
                        else
                            subPillText = string.format("|cffF56565" .. (L["TRAVEL_TRAM_PLATFORM_SWAP_FMT"] or "You are at Track %d (%s) — Next train on Track %d!") .. "|r", myTrack, stName, nextTrack)
                            subPillBorder = { 0.96, 0.30, 0.30, 0.85 }
                        end
                    end
                end

                local prefix = (dock.badgePrefix and dock.badgePrefix ~= "") and ("|cffE5B842" .. dock.badgePrefix .. "|r") or ""
                local nextLegTag = (dock.circuit and dock.nextLeg) and (" |cffA0AEC0(-> " .. dock.nextLeg .. ")|r") or ""
                barItems[#barItems + 1] = {
                    kind = dock.kind or "boat",
                    title = string.format("%s%s -> %s%s%s", prefix, kindName, destName, trackLabel, nextLegTag),
                    caption = caption,
                    remainingSec = remainingSec,
                    totalDuration = totalWait,
                    isWait = true,
                    isTimed = true,
                    isBoarding = isBoarding,
                    isRiding = false,
                    subPillText = subPillText,
                    subPillBorder = subPillBorder,
                }

                local visitKey = tostring(dock.serviceId) .. ":" .. tostring(dock.side)
                self.lastDockAlert = self.lastDockAlert or {}
                if (remainingSec <= 30 or isBoarding) and (not self.lastDockAlert[visitKey] or (nowTime - self.lastDockAlert[visitKey] > 180)) then
                    self.lastDockAlert[visitKey] = nowTime
                    local alertMsg = string.format("|cffE5B842[Travel]|r %s%s (%s): %s", kindName, trackLabel, dock.stationName or (L["TRAVEL_PLATFORM_DEFAULT"] or "Platform"), caption)
                    GLF:Print(alertMsg)
                end
            end
        end
    end

    if #barItems == 0 then
        return false
    end

    if (not GLF.db or not GLF.db.settings or GLF.db.settings.enableFlightHUD ~= false) and GLF.UI then
        if GLF.UI.UpdateMultiTravelHUD then
            GLF.UI:UpdateMultiTravelHUD(barItems)
        elseif GLF.UI.UpdateTravelHUD then
            GLF.UI:UpdateTravelHUD(barItems[1])
        end
    end

    return true
end

function TransitManager:GetActiveRide()
    local L = GLF.L or {}
    if self.wasRidingBoat then
        return {
            kind = self.wasRidingBoat.kind or "boat",
            dock = self.wasRidingBoat.dest or (L["TRAVEL_DESTINATION_DEFAULT"] or "Destination"),
            source = "glf",
        }
    end
    if self.wasRidingTram then
        return {
            kind = "tram",
            dock = (type(self.wasRidingTram) == "table" and self.wasRidingTram.dest) or self.wasRidingTram or "Deeprun Tram",
            source = "glf",
        }
    end
    return nil
end

-- ============================================================================
-- Local City Timetable & Walk ETA Calculation
-- ============================================================================
function TransitManager:GetLocalCityTransports()
    -- Refresh >= 30m stale sightings when opening/viewing the timetable (15m cooldown, zero reply storm)
    self:RefreshStaleSightings()

    local results = {}
    local transports = GLF.Data and GLF.Data.Transports
    if not transports then return results end

    local ux, uy, uz, uinst
    if UnitPosition then
        local ok, x, y, z, inst = pcall(UnitPosition, "player")
        if ok and x and y then
            ux, uy, uz, uinst = x, y, z, inst
        end
    end

    -- Fallback via C_Map if UnitPosition was nil
    if (not ux or not uy or uinst == nil) and C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition then
        local mapID = C_Map.GetBestMapForUnit("player")
        if mapID then
            local pos = C_Map.GetPlayerMapPosition(mapID, "player")
            if pos and C_Map.GetWorldPosFromMapPos then
                local ok, inst, wpos = pcall(C_Map.GetWorldPosFromMapPos, mapID, pos)
                if ok and wpos then
                    ux, uy, uz, uinst = wpos.x, wpos.y, 0, inst
                end
            end
        end
    end

    if not ux or not uy or uinst == nil then return results end

    local currentMapId = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local zoneText = (GetRealZoneText and GetRealZoneText()) or (GetZoneText and GetZoneText()) or ""
    local subZoneText = (GetSubZoneText and GetSubZoneText()) or ""
    local lowerZone = string.lower(zoneText .. " " .. subZoneText)

    local playerFactionBit = 3
    if UnitFactionGroup then
        local fac = UnitFactionGroup("player")
        if fac == "Alliance" then playerFactionBit = 1
        elseif fac == "Horde" then playerFactionBit = 2 end
    end

    for _, tr in ipairs(transports) do
        -- Filter out opposing faction-only transports (1=Alliance, 2=Horde, 3=Neutral/Both)
        local trFaction = tr.faction or 3
        local factionAllowed = (trFaction == 3) or (trFaction == playerFactionBit)
        if factionAllowed then
        -- Check side A
        local isLocalA = false
        local distA = 0
        if tr.a and tr.a[2] == uinst then
            distA = math.sqrt((ux - tr.a[3])^2 + (uy - tr.a[4])^2)
            local nameA = string.lower(tr.a[1] or "")
            if (currentMapId and tr.a[5] and currentMapId == tr.a[5])
                or (distA <= 2200)
                or (nameA ~= "" and string.find(lowerZone, nameA, 1, true)) then
                isLocalA = true
            end
        end

        -- Check side B (only for bidirectional routes!)
        local isLocalB = false
        local distB = 0
        if not tr.oneWay and tr.b and tr.b[2] == uinst then
            distB = math.sqrt((ux - tr.b[3])^2 + (uy - tr.b[4])^2)
            local nameB = string.lower(tr.b[1] or "")
            if (currentMapId and tr.b[5] and currentMapId == tr.b[5])
                or (distB <= 2200)
                or (nameB ~= "" and string.find(lowerZone, nameB, 1, true)) then
                isLocalB = true
            end
        end

        -- Special case: Inside Deeprun Tram instance (369)
        -- uy >= 1250 = Stormwind station (side A), uy < 1250 = Ironforge station (side B)
        if tr.kind == "tram" and (uinst == 369 or string.find(lowerZone, "deeprun", 1, true)) then
            if uy and uy >= 1250 then
                isLocalA = true
                distA = 0
            else
                isLocalB = true
                distB = 0
            end
        end

        -- Only include if player is at one of the terminals
        local depSide = nil
        local depInfo, arrInfo, dist
        if tr.oneWay then
            if isLocalA then
                depSide = "a"
                depInfo = tr.a
                arrInfo = tr.b
                dist = distA
            end
        else
            if isLocalA and not isLocalB then
                depSide = "a"
                depInfo = tr.a
                arrInfo = tr.b
                dist = distA
            elseif isLocalB and not isLocalA then
                depSide = "b"
                depInfo = tr.b
                arrInfo = tr.a
                dist = distB
            elseif isLocalA and isLocalB then
                -- Closer side
                if distA <= distB then
                    depSide = "a"
                    depInfo = tr.a
                    arrInfo = tr.b
                    dist = distA
                else
                    depSide = "b"
                    depInfo = tr.b
                    arrInfo = tr.a
                    dist = distB
                end
            end
        end

        if depSide and depInfo and arrInfo then
            local arrSec, depSec, isTimed, bestRouteId = self:GetNextArrival(tr.kind, tr.id, depSide)

            -- Dynamic player speed from GetUnitSpeed("player"):
            -- runSpeed (2nd return) includes boot speed enchants, Aspect of the Cheetah, Ghost Wolf,
            -- Travel Form, Sprint, talents, and active mount speed EVEN WHILE STANDING STILL!
            local isMounted = (IsMounted and IsMounted()) and true or false
            local effectiveSpeed = isMounted and 14.0 or 7.0
            if GetUnitSpeed and not (InCombatLockdown and InCombatLockdown()) then
                local okS, curSpd, runSpd = pcall(GetUnitSpeed, "player")
                if okS then
                    if curSpd and not isSecret(curSpd) and type(curSpd) == "number" and curSpd > 1.0 then
                        effectiveSpeed = curSpd
                    elseif runSpd and not isSecret(runSpd) and type(runSpd) == "number" and runSpd > 1.0 then
                        effectiveSpeed = runSpd
                    end
                end
            end
            local speedPct = math.floor((effectiveSpeed / 7.0) * 100 + 0.5)
            local walkSec = math.ceil(dist / effectiveSpeed)
            local mountSec = math.ceil(dist / math.max(14.0, effectiveSpeed))

            local L = GLF.L or {}
            local statusColor = "gray"
            local statusText = L["TRAVEL_STATUS_NO_DATA"] or "No timetable data"

            if isTimed and arrSec ~= nil then
                local deadlineSec = depSec or (arrSec + 60)
                if arrSec == 0 then
                    local remBoarding = depSec or 15
                    if walkSec <= (remBoarding - 3) then
                        statusColor = "green"
                        statusText = L["TRAVEL_STATUS_BOARDING_CATCH"] or "Boarding! You can make it!"
                    elseif walkSec <= remBoarding then
                        statusColor = "yellow"
                        statusText = L["TRAVEL_STATUS_BOARDING_HURRY"] or "Hurry, departing soon!"
                    else
                        statusColor = "red"
                        statusText = L["TRAVEL_STATUS_BOARDING_NOW"] or "Boarding now"
                    end
                else
                    -- Approaching / en route: factor in dock boarding wait time
                    if walkSec <= arrSec then
                        statusColor = "green"
                        statusText = L["TRAVEL_STATUS_COMFORTABLE"] or "Easy to catch"
                    elseif walkSec <= (deadlineSec - 8) then
                        statusColor = "green"
                        statusText = L["TRAVEL_STATUS_WAIT_AT_DOCK"] or "You'll make it! (Waits at dock)"
                    elseif walkSec <= deadlineSec then
                        statusColor = "yellow"
                        statusText = L["TRAVEL_STATUS_HURRY"] or "Hurry! Tight departure"
                    else
                        statusColor = "red"
                        statusText = L["TRAVEL_STATUS_MISSED"] or "Can't make it"
                    end
                end
            else
                -- Request sighting from guild if we don't have fresh data
                self:RequestTransitSighting(tr.id)
            end

            local toLabel = arrInfo[1]
            if tr.circuit and tr.nextLeg then
                toLabel = string.format(L["TRAVEL_CIRCUIT_FMT"] or "%s (-> %s circuit)", arrInfo[1], tr.nextLeg)
            end

            table.insert(results, {
                id = tr.id,
                kind = tr.kind,
                from = depInfo[1],
                to = toLabel,
                baseTo = arrInfo[1],
                circuit = tr.circuit,
                nextLeg = tr.nextLeg,
                dockX = depInfo[3],
                dockY = depInfo[4],
                distanceYards = math.floor(dist + 0.5),
                isDirect = (dist <= 450),
                walkSec = walkSec,
                mountSec = mountSec,
                speedPct = speedPct,
                isMounted = isMounted,
                arrSec = arrSec,
                depSec = depSec,
                isTimed = isTimed,
                isBoarding = (arrSec == 0),
                statusColor = statusColor,
                statusText = statusText,
                bestRouteId = bestRouteId,
            })
        end
        end -- factionAllowed
    end

    -- Sort direct local departures first, then by distance
    table.sort(results, function(x, y)
        if x.isDirect ~= y.isDirect then
            return x.isDirect
        end
        return x.distanceYards < y.distanceYards
    end)
    return results
end
