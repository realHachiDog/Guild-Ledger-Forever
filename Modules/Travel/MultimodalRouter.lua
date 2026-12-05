-- Guild Ledger: Forever - Modules/Travel/MultimodalRouter.lua
-- Multimodal Dijkstra Router: Pure Walk/Mount vs Flight Master vs Boat/Zeppelin/Tram vs Hearthstone
-- Strictly enforces discovered flight paths (FlightTracker:IsFlightKnown)

local ADDON_NAME, GLF = ...
local Router = {}
GLF.Modules = GLF.Modules or {}
GLF.Modules.MultimodalRouter = Router

local activeSearchJob = nil
local activeCoarseJob = nil
local activeSecondaryJob = nil
local searchGeneration = 0
local activeJourney = nil -- { destCont, destX, destY, destName, isDungeon, dungeonKey }
local routeCache = {}     -- key -> { best, all, at }
local cachedPostLegs = {} -- "cont:toX:toY" -> { fromX, fromY, points, at }

local function GetRouteStyle()
    local st = GLF and GLF.db and GLF.db.settings and GLF.db.settings.navRouteStyle
    if st == "fastest" or st == "balanced" or st == "roads" then
        return st
    end
    return "balanced"
end

function Router:RefreshRouteStyle()
    wipe(routeCache)
    wipe(cachedPostLegs)
    if activeJourney then
        self:ContinueActiveJourney()
    end
end

local function GetCharJourneyKey()
    local name = (UnitName and UnitName("player")) or "Player"
    local realm = (GetRealmName and GetRealmName()) or "Realm"
    return name .. "-" .. realm
end

local function SaveActiveJourney(j)
    if not GLF or not GLF.db then return end
    GLF.db.activeJourneyByChar = GLF.db.activeJourneyByChar or {}
    local key = GetCharJourneyKey()
    if not j then
        GLF.db.activeJourneyByChar[key] = nil
    else
        GLF.db.activeJourneyByChar[key] = {
            destCont = j.destCont,
            destX = j.destX,
            destY = j.destY,
            destName = j.destName,
            isDungeon = j.isDungeon and true or false,
            dungeonKey = j.dungeonKey,
            savedAt = GetServerTime and GetServerTime() or 0,
        }
    end
end

local function CancelActiveSearches()
    local nav = GLF.Modules and GLF.Modules.NavEngine
    if nav and nav.Cancel then
        if activeSearchJob then nav:Cancel(activeSearchJob) end
        if activeCoarseJob then nav:Cancel(activeCoarseJob) end
        if activeSecondaryJob then nav:Cancel(activeSecondaryJob) end
    end
    activeSearchJob = nil
    activeCoarseJob = nil
    activeSecondaryJob = nil
    searchGeneration = searchGeneration + 1
end

function Router:ClearJourney()
    activeJourney = nil
    SaveActiveJourney(nil)
    CancelActiveSearches()
end

-- Clears active Dungeon GPS navigation (HUD arrow + WorldMap/Minimap route) without touching manual map-pin routes
function Router:ClearDungeonNav(expectedDungeonKey)
    if not activeJourney or not activeJourney.isDungeon then return false end
    if expectedDungeonKey and activeJourney.dungeonKey and string.upper(tostring(expectedDungeonKey)) ~= string.upper(tostring(activeJourney.dungeonKey)) then
        return false
    end
    self:ClearJourney()
    if GLF.UI and GLF.UI.NavigationHUD and GLF.UI.NavigationHUD.HideHUD then
        GLF.UI.NavigationHUD:HideHUD(true)
    elseif GLF.UI and GLF.UI.RoutePainter and GLF.UI.RoutePainter.ClearRoute then
        GLF.UI.RoutePainter:ClearRoute()
    end
    if _G.Polestar and _G.Polestar.Nav and _G.Polestar.Nav.API and _G.Polestar.Nav.API.Cancel then
        pcall(_G.Polestar.Nav.API.Cancel, "GuildLedgerForever")
    end
    return true
end

function Router:GetActiveJourney()
    return activeJourney
end

function Router:GetPendingFlightTarget()
    if not activeJourney or not activeJourney.steps then return nil, nil end
    for _, st in ipairs(activeJourney.steps) do
        if st.action == "FLY" then
            return st.destId, st.toName
        end
    end
    return nil, nil
end

local function GetPlayerFactionProfile()
    if UnitFactionGroup then
        local faction = UnitFactionGroup("player")
        if faction == "Alliance" or faction == "Horde" then
            return faction
        end
    end
    return nil
end

-- Resolve exact street/ground elevation using Polestar's TrailFloor (capital cities)
-- or candidate floors from SurfacesAt (never blindly picking canal bottom lowestZ!)
local function ResolveFloorPoint(engine, contID, x, y, explicitZ, isGoal)
    local pt = { x = x, y = y }
    if explicitZ and explicitZ ~= 0 then
        pt.z = explicitZ
        if isGoal then pt.reach = 10 end
        return pt
    end
    if engine and engine.TrailFloor then
        local okT, tz = pcall(engine.TrailFloor, contID, x, y, 8)
        if okT and type(tz) == "number" then
            pt.z = tz
            if isGoal then pt.reach = 10 end
            return pt
        end
    end
    if not isGoal and engine and engine.SurfacesAt then
        local surfBuf = {}
        local okS, nSurf = pcall(engine.SurfacesAt, contID, x, y, surfBuf)
        if okS and type(nSurf) == "number" and nSurf > 0 then
            if nSurf == 1 then
                local s = surfBuf[1]
                local sz = (type(s) == "number") and s or (type(s) == "table" and (s.z or s[1])) or nil
                if type(sz) == "number" then pt.z = sz end
            else
                local floors = {}
                for si = 1, nSurf do
                    local s = surfBuf[si]
                    local sz = (type(s) == "number") and s or (type(s) == "table" and (s.z or s[1])) or nil
                    if type(sz) == "number" then
                        floors[#floors + 1] = sz
                    end
                end
                if #floors > 0 then pt.floors = floors end
            end
        end
    end
    return pt
end

local function GetTaxiNodeXY(nodeId)
    local nodes = GLF.Data and GLF.Data.TaxiNodes
    if not nodes or not nodeId then return nil, nil end
    for _, node in ipairs(nodes) do
        if node[1] == nodeId then
            return node[3], node[4]
        end
    end
    return nil, nil
end

-- Builds the exact physical bird flight trajectory using WoW client TaxiPathNode tracks (GLF.Data.FlightTracks),
-- falling back to a smooth quadratic Bezier arc only if a specific hop has no recorded track.
local function BuildFlightArcPoints(st)
    local tracks = GLF.Data and GLF.Data.FlightTracks
    local hopIds = {}
    if st.hops and #st.hops >= 2 then
        hopIds = st.hops
    elseif st.originId and st.destId then
        hopIds = { st.originId, st.destId }
    end

    local curve = {}
    if #hopIds >= 2 then
        for i = 1, #hopIds - 1 do
            local aId, bId = hopIds[i], hopIds[i + 1]
            local track = tracks and tracks[aId] and tracks[aId][bId]
            if track and #track >= 4 then
                local startJ = (#curve > 0) and 3 or 1
                for j = startJ, #track, 2 do
                    local wx, wy = track[j], track[j + 1]
                    if wx and wy then
                        table.insert(curve, { x = wx, y = wy })
                    end
                end
            else
                -- Fallback curved arc for a hop without a physical track
                local ax, ay = GetTaxiNodeXY(aId)
                local bx, by = GetTaxiNodeXY(bId)
                if not ax then ax, ay = st.fromX, st.fromY end
                if not bx then bx, by = st.toX, st.toY end
                if ax and ay and bx and by then
                    local dx, dy = bx - ax, by - ay
                    local len = math.sqrt(dx * dx + dy * dy)
                    local bulge = math.min(len * 0.10, 420)
                    local nx, ny = (len > 1) and (-dy / len) or 0, (len > 1) and (dx / len) or 0
                    local ctrlX = (ax + bx) * 0.5 + nx * bulge
                    local ctrlY = (ay + by) * 0.5 + ny * bulge
                    local startStep = (#curve > 0) and 1 or 0
                    for s = startStep, 12 do
                        local t = s / 12
                        local inv = 1 - t
                        table.insert(curve, {
                            x = inv * inv * ax + 2 * inv * t * ctrlX + t * t * bx,
                            y = inv * inv * ay + 2 * inv * t * ctrlY + t * t * by,
                        })
                    end
                end
            end
        end
    end

    if #curve < 2 then
        return {
            { x = st.fromX, y = st.fromY },
            { x = st.toX, y = st.toY },
        }
    end
    return curve
end

function Router:StartStandaloneNav(continentID, destX, destY, destLabel, firstStep, isReroute, bestRoute)
    -- Respect user's GPS Navigation master toggle
    if GLF.db and GLF.db.settings and GLF.db.settings.navEnabled == false then
        CancelActiveSearches()
        if GLF.UI and GLF.UI.NavigationHUD and GLF.UI.NavigationHUD.HideHUD then
            GLF.UI.NavigationHUD:HideHUD(true)
        end
        return
    end
    local pX, pY, pZ, pInst
    if UnitPosition then
        local ok, x, y, z, inst = pcall(UnitPosition, "player")
        if ok and x and y then
            pX, pY, pZ, pInst = x, y, z, inst
        end
    end

    CancelActiveSearches()
    local myGen = searchGeneration

    -- Route the current walking leg to firstStep (e.g. Deeprun Tram entrance, Flight Master, Boat Dock)
    local legX = (firstStep and firstStep.x) or destX
    local legY = (firstStep and firstStep.y) or destY
    local legCont = (firstStep and firstStep.cont) or pInst or continentID
    local legLabel = destLabel
    if firstStep and firstStep.x and firstStep.y and (math.abs(legX - destX) > 25 or math.abs(legY - destY) > 25) then
        legLabel = firstStep.text or destLabel
    end

    -- Build full multi-leg route geometry for WorldMap (Polestar-style: ALL walk legs + transit/flight legs!)
    local legs = nil
    local postLegQueue = {}
    local nextStep = (bestRoute and bestRoute.steps and bestRoute.steps[2]) or nil
    local hasMoreSteps = (nextStep ~= nil)
    local tramDest = nil
    if bestRoute and bestRoute.steps then
        for _, st in ipairs(bestRoute.steps) do
            if st.action == "TRANSIT" and st.kind == "tram" and st.toName then
                tramDest = st.toName
                break
            end
        end
    end

    local isCastFirst = firstStep and (firstStep.action == "HEARTH" or firstStep.action == "TELEPORT")

    if not isReroute then
        legs = {}
        if isCastFirst then
            -- Step 1 is Hearthstone / Class Teleport: draw a subtle transit line to the teleport destination (NOT to the final pin!)
            if pX and pY and firstStep.toX and firstStep.toY and (firstStep.toCont == nil or firstStep.toCont == pInst) then
                table.insert(legs, {
                    kind = "transit",
                    active = false,
                    continent = pInst or legCont,
                    points = {
                        { x = pX, y = pY },
                        { x = firstStep.toX, y = firstStep.toY },
                    },
                })
            end
        else
            table.insert(legs, {
                kind = "walk",
                active = true,
                continent = legCont,
                points = {
                    { x = pX or legX, y = pY or legY },
                    { x = legX, y = legY },
                },
            })
        end

        if bestRoute and bestRoute.steps and #bestRoute.steps >= 2 then
            for si = 2, #bestRoute.steps do
                local st = bestRoute.steps[si]
                if (st.action == "FLY" or st.action == "TRANSIT") and st.fromX and st.fromY and st.toX and st.toY then
                    local sCont = st.fromCont or legCont
                    local sToCont = st.toCont or continentID
                    if sCont == sToCont then
                        local legPts
                        if st.action == "FLY" then
                            legPts = BuildFlightArcPoints(st)
                        else
                            legPts = {
                                { x = st.fromX, y = st.fromY },
                                { x = st.toX, y = st.toY },
                            }
                        end
                        table.insert(legs, {
                            kind = (st.action == "FLY") and "flight" or "transit",
                            active = false,
                            continent = sCont,
                            points = legPts,
                        })
                    end
                elseif st.action == "WALK" and st.fromX and st.fromY and st.x and st.y then
                    local walkIdx = #legs + 1
                    local wCont = st.cont or continentID
                    table.insert(legs, {
                        kind = "walk",
                        active = false,
                        continent = wCont,
                        points = {
                            { x = st.fromX, y = st.fromY },
                            { x = st.x, y = st.y },
                        },
                    })
                    -- Queue EVERY subsequent walk leg for background navmesh refinement!
                    table.insert(postLegQueue, {
                        legIndex = walkIdx,
                        continent = wCont,
                        fromX = st.fromX,
                        fromY = st.fromY,
                        fromZ = st.fromZ,
                        toX = st.x,
                        toY = st.y,
                    })
                end
            end
        end

        if GLF.UI and GLF.UI.RoutePainter then
            if GLF.UI.RoutePainter.SetMultiLegRoute and #legs > 0 then
                GLF.UI.RoutePainter:SetMultiLegRoute(legs, legCont, legLabel)
            elseif legs[1] and legs[1].points then
                GLF.UI.RoutePainter:SetRoute(legs[1].points, legCont, legLabel)
            end
        end

        if GLF.UI and GLF.UI.NavigationHUD then
            GLF.UI.NavigationHUD:StartNavigation({
                targetName = legLabel,
                targetContinent = legCont,
                targetX = legX,
                targetY = legY,
                finalDestX = destX,
                finalDestY = destY,
                finalDestName = destLabel,
                currentStepX = legX,
                currentStepY = legY,
                currentStepText = firstStep and firstStep.text or destLabel,
                firstStep = firstStep,
                hasMoreSteps = hasMoreSteps,
                nextStep = nextStep,
                tramDest = tramDest,
                allSteps = bestRoute and bestRoute.steps,
                totalSec = bestRoute and bestRoute.totalSec,
                points = legs[1] and legs[1].points or nil,
            })
        end
    end

    -- If Step 1 is a cast action (Hearthstone / Class Teleport), refine post-teleport walk legs with FindCoarse!
    if isCastFirst then
        local nav = GLF.Modules and GLF.Modules.NavEngine
        if nav and nav.FindCoarse and #postLegQueue > 0 then
            local profile = GetPlayerFactionProfile()
            local isGhost = (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) and true or false
            if nav.Rush then nav:Rush(true) end
            for _, info in ipairs(postLegQueue) do
                local capturedInfo = info
                local cJob = nav:FindCoarse(capturedInfo.continent, { x = capturedInfo.fromX, y = capturedInfo.fromY }, { x = capturedInfo.toX, y = capturedInfo.toY }, function(cPts)
                    if myGen ~= searchGeneration then return end
                    if cPts and #cPts > 1 and GLF.UI and GLF.UI.RoutePainter and GLF.UI.RoutePainter.UpdateLegPoints then
                        GLF.UI.RoutePainter:UpdateLegPoints(capturedInfo.legIndex, cPts)
                    end
                end, {
                    waterWalking = isGhost,
                    profile = profile,
                    style = GetRouteStyle(),
                })
                if type(cJob) == "table" then cJob.urgent = true end
            end
        end
        return
    end

    -- Query Autonomous On-Demand Navmesh Pathfinder (GLF.Modules.NavEngine)
    local nav = GLF.Modules and GLF.Modules.NavEngine
    if nav and pInst == legCont and pX and pY then
        local engine = nav.GetEngine and nav:GetEngine(legCont)
        local profile = GetPlayerFactionProfile()
        local isGhost = (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) and true or false
        local walkLvl = (UnitLevel and UnitLevel("player")) or 0
        local homeHub = nil
        if profile and engine and engine.HubAt then
            local okH1, h1 = pcall(engine.HubAt, legCont, pX, pY, profile)
            local okH2, h2 = pcall(engine.HubAt, legCont, legX, legY, profile)
            if (okH1 and h1) or (okH2 and h2) then
                homeHub = true
            end
        end

        -- Always pass walkLevel so GuildLedger_Nav runs Safe.find (Polestar's wall-checked, roof-avoiding city router!)
        local opts = {
            waterWalking = isGhost,
            profile = profile,
            style = GetRouteStyle(),
            walkLevel = walkLvl,
            homeHub = homeHub,
        }
        local detailedReceived = false

        local postQueueIdx = 0
        local function SearchNextPostLeg()
            if myGen ~= searchGeneration then return end
            postQueueIdx = postQueueIdx + 1
            local info = postLegQueue[postQueueIdx]
            if not info then
                if nav.Rush then nav:Rush(false) end
                return
            end
            if InCombatLockdown and InCombatLockdown() then
                if nav.Rush then nav:Rush(false) end
                return
            end
            -- Refine every post-leg (including remote continents) in the background after Leg 1 finishes,
            -- so zoomed-in remote continent maps get the exact 3D road path AND it's pre-cached for 0ms upon arrival!
            local targetCont = info.continent
            local targetEngine = nav.GetEngine and nav:GetEngine(targetCont)
            if not targetEngine then
                SearchNextPostLeg()
                return
            end
            local pFrom = ResolveFloorPoint(targetEngine, targetCont, info.fromX, info.fromY, info.fromZ, false)
            local pTo = ResolveFloorPoint(targetEngine, targetCont, info.toX, info.toY, info.toZ, true)
            local postOpts = {
                waterWalking = isGhost,
                profile = profile,
                style = GetRouteStyle(),
                walkLevel = walkLvl,
            }

            if nav.Rush then nav:Rush(false) end
            activeSecondaryJob = nav:FindPath(targetCont, pFrom, pTo, function(pts)
                if myGen ~= searchGeneration then return end
                if pts and #pts > 1 and not pts.isEstimate then
                    -- Cache precomputed post-transit/post-flight leg for 0ms instant display upon arrival!
                    local cKey = string.format("%d:%d:%d", targetCont, math.floor(info.toX + 0.5), math.floor(info.toY + 0.5))
                    cachedPostLegs[cKey] = {
                        fromX = info.fromX,
                        fromY = info.fromY,
                        points = pts,
                        at = GetTime and GetTime() or 0,
                    }
                    if GLF.UI and GLF.UI.RoutePainter and GLF.UI.RoutePainter.UpdateLegPoints then
                        GLF.UI.RoutePainter:UpdateLegPoints(info.legIndex, pts)
                    end
                end
                SearchNextPostLeg()
            end, postOpts)
        end

        -- Launch instant entrance-graph road sketches (FindCoarse, urgent) for ALL post-legs IMMEDIATELY
        -- (without waiting for Leg 1's full Safe.find!), so cross-continent pins on Blizzard WorldMap draw in < 1-2s!
        local function LaunchPostLegCoarseSketches()
            if not (nav.FindCoarse and #postLegQueue > 0) then return end
            for _, info in ipairs(postLegQueue) do
                local capturedInfo = info
                local cJob = nav:FindCoarse(capturedInfo.continent, { x = capturedInfo.fromX, y = capturedInfo.fromY }, { x = capturedInfo.toX, y = capturedInfo.toY }, function(cPts)
                    if myGen ~= searchGeneration then return end
                    if cPts and #cPts > 1 and GLF.UI and GLF.UI.RoutePainter and GLF.UI.RoutePainter.UpdateLegPoints then
                        GLF.UI.RoutePainter:UpdateLegPoints(capturedInfo.legIndex, cPts)
                    end
                end, {
                    waterWalking = isGhost,
                    profile = profile,
                    style = GetRouteStyle(),
                })
                if type(cJob) == "table" then cJob.urgent = true end
            end
        end

        local function ApplyLeg1Route(points, isDetailed)
            if myGen ~= searchGeneration then return end
            if not points or #points < 2 then return end
            if not isDetailed and detailedReceived then return end
            if isDetailed then
                detailedReceived = true
                if #postLegQueue == 0 and nav.Rush then nav:Rush(false) end
            end

            if GLF.UI and GLF.UI.RoutePainter then
                if GLF.UI.RoutePainter.UpdateLegPoints then
                    GLF.UI.RoutePainter:UpdateLegPoints(1, points)
                else
                    GLF.UI.RoutePainter:SetRoute(points, legCont, legLabel)
                end
            end
            if GLF.UI and GLF.UI.NavigationHUD then
                GLF.UI.NavigationHUD:SetNavmeshPath(points, (not isDetailed) or isReroute, isDetailed)
            end
            if isDetailed and #postLegQueue > 0 then
                SearchNextPostLeg()
            end
        end

        -- Check if we already precomputed this exact walking leg during flight / tram! (0ms instant hit)
        if not isReroute then
            local preKey = string.format("%d:%d:%d", legCont, math.floor(legX + 0.5), math.floor(legY + 0.5))
            local hit = cachedPostLegs[preKey]
            local nowT = GetTime and GetTime() or 0
            if hit and hit.points and #hit.points >= 2 and (nowT - (hit.at or 0)) < 900 then
                local dFrom = math.sqrt((pX - hit.fromX)^2 + (pY - hit.fromY)^2)
                if dFrom <= 90 then
                    LaunchPostLegCoarseSketches()
                    ApplyLeg1Route(hit.points, true)
                    return
                end
            end
        end

        local fromPt = ResolveFloorPoint(engine, legCont, pX, pY, (pZ and pZ ~= 0) and pZ or nil, false)
        local toPt = ResolveFloorPoint(engine, legCont, legX, legY, firstStep and firstStep.z or nil, true)

        -- Activate Rush mode (6 ms/frame) until Leg 1 lands so the route draws almost instantly
        if nav.Rush then nav:Rush(true) end
        if GLF.UI and GLF.UI.NavigationHUD and GLF.UI.NavigationHUD.SetSearching then
            GLF.UI.NavigationHUD:SetSearching(true)
        end

        -- Step 0: Instant ~1-frame entrance graph sketch (FindCoarse) for Leg 1 AND all post-legs immediately!
        if not isReroute and nav.FindCoarse then
            activeCoarseJob = nav:FindCoarse(legCont, { x = pX, y = pY }, { x = legX, y = legY }, function(points)
                ApplyLeg1Route(points, false)
            end, opts)
            if type(activeCoarseJob) == "table" then activeCoarseJob.urgent = true end
        end
        if not isReroute then
            LaunchPostLegCoarseSketches()
        end

        -- Step A: Full Detailed Safe Navmesh Walking Route for Leg 1 (urgent)
        local function QueryFind(fPt, tPt, allowNoZRetry)
            activeSearchJob = nav:FindPath(legCont, fPt, tPt, function(points)
                if myGen ~= searchGeneration then return end
                if points and #points > 1 and not points.isEstimate then
                    ApplyLeg1Route(points, true)
                elseif allowNoZRetry then
                    -- Retry Safe.find without strict Z on endpoints, keeping walkLevel so it NEVER cuts through buildings!
                    QueryFind({ x = pX, y = pY }, { x = legX, y = legY }, false)
                else
                    if nav.Rush then nav:Rush(false) end
                    if GLF.UI and GLF.UI.NavigationHUD and GLF.UI.NavigationHUD.SetSearching then
                        GLF.UI.NavigationHUD:SetSearching(false)
                    end
                    if #postLegQueue > 0 then
                        SearchNextPostLeg()
                    end
                end
            end, opts)
            if type(activeSearchJob) == "table" then activeSearchJob.urgent = true end
        end

        QueryFind(fromPt, toPt, (fromPt.z ~= nil or fromPt.floors ~= nil or toPt.z ~= nil))
    end
end

function Router:ContinueActiveJourney()
    if not activeJourney then return false end
    if _G.Polestar then return false end
    local onTaxi = (GLF.Compat and GLF.Compat.IsOnTaxi and GLF.Compat.IsOnTaxi()) or (UnitOnTaxi and UnitOnTaxi("player"))
    if onTaxi then return false end

    local pX, pY, _, pInst
    if UnitPosition then
        local ok, x, y, _, inst = pcall(UnitPosition, "player")
        if ok and x and y then pX, pY, pInst = x, y, inst end
    end
    -- Entered a dungeon/raid instance (not Deeprun Tram 369) -> arrived inside! Clear Dungeon GPS automatically
    local inInst = IsInInstance and select(1, IsInInstance())
    if inInst and pInst ~= 369 and activeJourney.isDungeon then
        self:ClearDungeonNav()
        return false
    end

    -- While inside Deeprun Tram (369), NavigationHUD handles inside-station & exit guidance directly!
    if not pInst or pInst == 369 then return false end

    -- Already arrived at final destination? Clear route & HUD!
    if pInst == activeJourney.destCont then
        local dFinal = math.sqrt((pX - activeJourney.destX)^2 + (pY - activeJourney.destY)^2)
        if dFinal <= 25 then
            self:ClearJourney()
            if C_Map and C_Map.HasUserWaypoint and C_Map.HasUserWaypoint() and C_Map.ClearUserWaypoint then
                pcall(C_Map.ClearUserWaypoint)
            end
            if GLF.UI and GLF.UI.NavigationHUD and GLF.UI.NavigationHUD.HideHUD then
                GLF.UI.NavigationHUD:HideHUD(true)
            end
            return false
        end
    end

    local best = self:FindBestRoute(activeJourney.destCont, activeJourney.destX, activeJourney.destY, activeJourney.destName)
    if not best then return false end

    activeJourney.steps = best.steps
    local firstStep = best.steps and best.steps[1]
    self:StartStandaloneNav(activeJourney.destCont, activeJourney.destX, activeJourney.destY, activeJourney.destName, firstStep, false, best)
    return true
end

function Router:RequestReroute(navData, existingPoints, curSegIdx)
    if not navData or not navData.targetContinent or not navData.targetX or not navData.targetY then return end

    -- Fast Local Rejoin Reroute: if we have an existing detailed path, search a short bridge to a point
    -- ~180 yards ahead on the existing path and stitch it onto the remaining tail (10x faster than full search!)
    local nav = GLF.Modules and GLF.Modules.NavEngine
    if nav and existingPoints and #existingPoints >= 6 and UnitPosition then
        local ok, pX, pY, pZ, pInst = pcall(UnitPosition, "player")
        if ok and pX and pY and pInst == navData.targetContinent then
            local startIdx = math.max(1, (curSegIdx or 1) + 1)
            local stitchIdx = nil
            local walked = 0
            for i = startIdx, #existingPoints - 1 do
                local ax = existingPoints[i].x or existingPoints[i][1]
                local ay = existingPoints[i].y or existingPoints[i][2]
                local bx = existingPoints[i + 1].x or existingPoints[i + 1][1]
                local by = existingPoints[i + 1].y or existingPoints[i + 1][2]
                walked = walked + math.sqrt((bx - ax)^2 + (by - ay)^2)
                if walked >= 160 then
                    stitchIdx = i + 1
                    break
                end
            end

            if stitchIdx and stitchIdx < #existingPoints - 1 then
                local sx = existingPoints[stitchIdx].x or existingPoints[stitchIdx][1]
                local sy = existingPoints[stitchIdx].y or existingPoints[stitchIdx][2]
                local dToStitch = math.sqrt((pX - sx)^2 + (pY - sy)^2)
                if dToStitch <= 320 then
                    CancelActiveSearches()
                    local myGen = searchGeneration
                    local engine = nav.GetEngine and nav:GetEngine(pInst)
                    local fromPt = ResolveFloorPoint(engine, pInst, pX, pY, (pZ and pZ ~= 0) and pZ or nil, false)
                    local toPt = ResolveFloorPoint(engine, pInst, sx, sy, nil, true)
                    local opts = {
                        waterWalking = (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) and true or false,
                        profile = GetPlayerFactionProfile(),
                        style = GetRouteStyle(),
                        walkLevel = (UnitLevel and UnitLevel("player")) or 0,
                    }
                    activeSearchJob = nav:FindPath(pInst, fromPt, toPt, function(bridge)
                        if myGen ~= searchGeneration then return end
                        if bridge and #bridge >= 2 and not bridge.isEstimate then
                            local merged = {}
                            for k = 1, #bridge do merged[#merged + 1] = bridge[k] end
                            for k = stitchIdx + 1, #existingPoints do merged[#merged + 1] = existingPoints[k] end
                            if GLF.UI and GLF.UI.RoutePainter and GLF.UI.RoutePainter.UpdateLegPoints then
                                GLF.UI.RoutePainter:UpdateLegPoints(1, merged)
                            end
                            if GLF.UI and GLF.UI.NavigationHUD then
                                GLF.UI.NavigationHUD:SetNavmeshPath(merged, true, true)
                            end
                        else
                            -- Fallback to full reroute
                            self:StartStandaloneNav(navData.targetContinent, navData.targetX, navData.targetY, navData.targetName, nil, true)
                        end
                    end, opts)
                    if type(activeSearchJob) == "table" then activeSearchJob.urgent = true end
                    return
                end
            end
        end
    end

    self:StartStandaloneNav(navData.targetContinent, navData.targetX, navData.targetY, navData.targetName, nil, true)
end

local function FormatTime(seconds)
    if GLF and GLF.FormatTime then return GLF:FormatTime(seconds) end
    seconds = math.max(0, math.floor((seconds or 0) + 0.5))
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

local function GetMapXYFromWorld(continent, wx, wy, mapID)
    if not (C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D and mapID and wx and wy and continent) then return nil end
    local ok, first, second = pcall(C_Map.GetMapPosFromWorldPos, continent, CreateVector2D(wx, wy), mapID)
    if not ok then return nil end
    local mx, my
    if type(first) == "number" and type(second) == "number" then
        mx, my = first, second
    elseif type(first) == "table" then
        if first.x and first.y then mx, my = first.x, first.y
        elseif first.GetXY then mx, my = first:GetXY() end
    elseif type(second) == "table" then
        if second.x and second.y then mx, my = second.x, second.y
        elseif second.GetXY then mx, my = second:GetXY() end
    end
    if type(mx) == "number" and type(my) == "number" and mx >= 0 and mx <= 1 and my >= 0 and my <= 1 then
        return mx, my
    end
    return nil
end

local function GetGroundSpeed()
    -- Base run speed is 7.0 yd/s.
    -- If mounted, speed is ~14.0 yd/s (60% or 100% mount).
    if IsMounted and IsMounted() then
        return 14.0
    end
    -- Check if character has a mount in bags/spells
    local level = UnitLevel("player")
    if level >= 40 then
        return 12.0 -- average estimate including mounting up
    end
    return 7.0
end

function Router:FindNearestKnownFlightNode(inst, x, y)
    local ft = GLF.Modules and GLF.Modules.FlightTracker
    if not ft then return nil, math.huge end

    local nodes = GLF.Data and GLF.Data.TaxiNodes
    if not nodes then return nil, math.huge end

    local fac = GetPlayerFactionProfile()
    local myFaction = (fac == "Horde" and 2) or (fac == "Alliance" and 1) or 3
    local myClass = nil
    if UnitClass then
        local _, cf = UnitClass("player")
        myClass = cf
    end

    local bestNode = nil
    local bestDist = math.huge

    -- GLF.Data.TaxiNodes format: { [1]=nodeId, [2]=continent, [3]=wx, [4]=wy, [5]=mapId, [6]=mx, [7]=my, [8]=faction, [9]=name, [10]=classReq }
    for _, node in ipairs(nodes) do
        local nodeId = node[1]
        local nodeCont = node[2]
        local nodeX = node[3]
        local nodeY = node[4]
        local nodeFac = node[8] or 3
        local nodeName = node[9] or ("Flight #" .. tostring(nodeId))
        local nodeClass = node[10]

        if nodeId and nodeCont == inst and nodeX and nodeY
            and (nodeFac == 3 or nodeFac == myFaction)
            and (not nodeClass or nodeClass == myClass)
            and ft:IsFlightKnown(nodeId)
        then
            local dist = math.sqrt((x - nodeX)^2 + (y - nodeY)^2)
            if dist < bestDist then
                bestDist = dist
                local tz = GLF.Data and GLF.Data.TaxiZ and GLF.Data.TaxiZ[nodeId]
                bestNode = { id = nodeId, name = nodeName, x = nodeX, y = nodeY, z = tz, dist = dist }
            end
        end
    end

    return bestNode, bestDist
end

local function GetItemCountSafe(itemId)
    if GLF.Compat and GLF.Compat.GetItemCount then return GLF.Compat.GetItemCount(itemId) or 0 end
    if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(itemId) or 0 end
    if GetItemCount then return GetItemCount(itemId) or 0 end
    return 0
end

local function GetItemCooldownRem(itemId)
    local start, dur
    if C_Container and C_Container.GetItemCooldown then
        start, dur = C_Container.GetItemCooldown(itemId)
    elseif GetItemCooldown then
        start, dur = GetItemCooldown(itemId)
    end
    if start and dur and dur > 1.5 then
        local rem = (start + dur) - (GetTime and GetTime() or 0)
        return math.max(0, rem)
    end
    return 0
end

local function IsSpellKnownSafe(spellId)
    if GLF.Compat and GLF.Compat.IsSpellKnown then return GLF.Compat.IsSpellKnown(spellId) and true or false end
    if IsPlayerSpell then return IsPlayerSpell(spellId) and true or false end
    return false
end

local function GetSpellCooldownRem(spellId)
    local start, dur
    if GLF.Compat and GLF.Compat.GetSpellCooldown then
        start, dur = GLF.Compat.GetSpellCooldown(spellId)
    elseif GetSpellCooldown then
        start, dur = GetSpellCooldown(spellId)
    end
    if start and dur and dur > 1.5 then
        local rem = (start + dur) - (GetTime and GetTime() or 0)
        return math.max(0, rem)
    end
    return 0
end

local function ResolveBindInn()
    if not GetBindLocation then return nil end
    local bind = GetBindLocation()
    if not bind or bind == "" then return nil end
    local lBind = string.lower(bind)
    local inns = GLF.Data and GLF.Data.Inns
    if not inns then return nil end
    for _, inn in ipairs(inns) do
        for _, n in ipairs(inn.names or {}) do
            if string.lower(n) == lBind or string.find(lBind, string.lower(n), 1, true) then
                return inn, bind
            end
        end
    end
    return nil
end

local function GetAvailableTeleports(facBit)
    local list = {}
    if GLF.db and GLF.db.settings and GLF.db.settings.navUseTeleports == false then return list end
    if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return list end
    local inn, bindName = ResolveBindInn()

    -- 1. Hearthstone (item 6948)
    if inn and GetItemCountSafe(6948) > 0 and GetItemCooldownRem(6948) <= 0 then
        table.insert(list, {
            action = "HEARTH",
            item = 6948,
            name = "Hearthstone -> " .. (bindName or "Inn"),
            toName = bindName or "Inn",
            castSec = 15,
            minSavings = 60, -- only suggest Hearthstone if it saves at least 60s
            cont = inn.c,
            x = inn.wx,
            y = inn.wy,
        })
    end

    -- 2. Class Teleports (Mage, Druid Moonglade, Shaman Astral Recall)
    local tps = GLF.Data and GLF.Data.Teleports
    if tps then
        for _, tp in ipairs(tps) do
            if (not tp.faction or tp.faction == 3 or tp.faction == facBit)
                and IsSpellKnownSafe(tp.spell)
                and GetSpellCooldownRem(tp.spell) <= 0
                and (not tp.reagent or GetItemCountSafe(tp.reagent) > 0)
            then
                if tp.bind and inn then
                    table.insert(list, {
                        action = "TELEPORT",
                        spell = tp.spell,
                        name = tp.name .. " -> " .. (bindName or "Inn"),
                        toName = bindName or "Inn",
                        castSec = (tp.cast or 10) + 5,
                        minSavings = 45,
                        cont = inn.c,
                        x = inn.wx,
                        y = inn.wy,
                    })
                elseif tp.to then
                    table.insert(list, {
                        action = "TELEPORT",
                        spell = tp.spell,
                        name = tp.name,
                        toName = tp.to[1],
                        castSec = (tp.cast or 10) + 5,
                        minSavings = 25,
                        cont = tp.to[2],
                        x = tp.to[3],
                        y = tp.to[4],
                    })
                end
            end
        end
    end
    return list
end

function Router:FindBestRoute(destInst, destX, destY, destName, skipCache)
    local px, py, pz, pInst
    if UnitPosition then
        local ok, x, y, z, inst = pcall(UnitPosition, "player")
        if ok and x and y then
            px, py, pz, pInst = x, y, z, inst
        end
    end
    if not pInst or not px or not py then return nil end

    -- Fast 10-second Route Cache (eliminates repeated computation on LFG UI refreshes)
    local nowT = GetTime and GetTime() or 0
    local cacheKey = string.format("%d:%d:%d->%d:%d:%d",
        pInst, math.floor(px / 40), math.floor(py / 40),
        destInst or -1, math.floor((destX or 0) / 40), math.floor((destY or 0) / 40))
    if not skipCache and routeCache[cacheKey] and (nowT - routeCache[cacheKey].at) < 10 then
        return routeCache[cacheKey].best, routeCache[cacheKey].all
    end

    local speed = GetGroundSpeed()
    local tm = GLF.Modules and GLF.Modules.TransitManager
    local ft = GLF.Modules and GLF.Modules.FlightTracker

    local candidateRoutes = {}

    -- Unified ground walk estimator:
    -- Short local walks (<= 600 yd, e.g. town walk to a Flight Master or dock) use 1.20x road factor;
    -- longer cross-zone treks scale smoothly up to 2.50x at >= 1500 yd to reflect real winding roads
    -- and mountain passes. Using the SAME function for both direct walks and Flight Master approach/exit
    -- walks preserves cost consistency (so a Hearthstone + Fly back to your current Flight Master can
    -- never get an artificial 1.20x vs 2.50x discount over walking directly).
    local function EstimateWalkSec(distYards)
        local effDist
        if distYards <= 600 then
            effDist = distYards * 1.20
        elseif distYards <= 1500 then
            local t = (distYards - 600) / 900
            effDist = distYards * (1.20 + t * 1.30) -- 1.20x -> 2.50x
        else
            effDist = distYards * 2.50
        end
        return effDist / speed
    end

    local fac = GetPlayerFactionProfile()
    local facBit = (fac == "Alliance" and 1) or (fac == "Horde" and 2) or 3
    local transports = GLF.Data and GLF.Data.Transports

    local function GetSideBoardXYZ(side)
        if not side then return nil, nil, nil end
        local extra = side[10]
        if type(extra) == "table" then
            return extra.wx or side[3], extra.wy or side[4], extra.z
        elseif type(extra) == "number" then
            return side[3], side[4], extra
        end
        return side[3], side[4], nil
    end

    -- Helper: Finds the fastest same-continent travel plan between (fx, fy) and (tx, ty)
    -- Considers: Ground walk, Flight Master, Deeprun Tram, and Deeprun Tram + Flight Master combo!
    local L = GLF.L or {}
    local function FindBestSameContinentPlan(inst, fx, fy, tx, ty, label, startZ, targetZ)
        local plans = {}
        local defDest = L["TRAVEL_DESTINATION_DEFAULT"] or "Destination"

        -- 1. Direct Ground Walk / Mount
        local gDist = math.sqrt((fx - tx)^2 + (fy - ty)^2)
        local gSec = EstimateWalkSec(gDist)
        table.insert(plans, {
            type = "GROUND",
            totalSec = gSec,
            dist = gDist,
            summary = string.format("Ground (%s, %.0f yd)", FormatTime(gSec), gDist),
            steps = {
                { action = "WALK", text = string.format(L["NAV_STEP_WALK_DEST_FMT"] or "Go to destination: %s", label or defDest), duration = gSec, fromX = fx, fromY = fy, fromZ = startZ, x = tx, y = ty, z = targetZ, cont = inst }
            }
        })

        -- 2. Flight Master Hop(s)
        local originFM, distToOrigin = nil, math.huge
        local targetFM, distFromTarget = nil, math.huge
        if ft and ft.EstimateFlightDijkstra then
            originFM, distToOrigin = self:FindNearestKnownFlightNode(inst, fx, fy)
            targetFM, distFromTarget = self:FindNearestKnownFlightNode(inst, tx, ty)

            if originFM and targetFM and (originFM.id ~= targetFM.id) then
                local flightSec, hops = ft:EstimateFlightDijkstra(originFM.id, targetFM.id)
                if flightSec and flightSec > 0 then
                    local w1 = EstimateWalkSec(distToOrigin)
                    local w2 = EstimateWalkSec(distFromTarget)
                    local tot = w1 + flightSec + w2
                    local hopText = (hops and #hops > 2) and string.format(" (%d)", #hops - 2) or ""
                    table.insert(plans, {
                        type = "FLIGHT",
                        totalSec = tot,
                        summary = string.format("%s -> %s%s (%s)", originFM.name, targetFM.name, hopText, FormatTime(tot)),
                        steps = {
                            { action = "WALK", text = string.format(L["NAV_STEP_WALK_FM_FMT"] or "Go to Flight Master: %s", originFM.name), duration = w1, fromX = fx, fromY = fy, fromZ = startZ, x = originFM.x, y = originFM.y, z = originFM.z, cont = inst },
                            { action = "FLY", text = string.format(L["NAV_STEP_FLY_FMT"] or "Fly: %s -> %s", originFM.name, targetFM.name), duration = flightSec, originId = originFM.id, destId = targetFM.id, hops = hops, toName = targetFM.name, fromX = originFM.x, fromY = originFM.y, toX = targetFM.x, toY = targetFM.y, fromCont = inst, toCont = inst },
                            { action = "WALK", text = string.format(L["NAV_STEP_WALK_DEST_FMT"] or "Go to destination: %s", label or defDest), duration = w2, fromX = targetFM.x, fromY = targetFM.y, fromZ = targetFM.z, x = tx, y = ty, z = targetZ, cont = inst }
                        }
                    })
                end
            end
        end

        -- 3. Same-continent Transports (e.g. Deeprun Tram SW <-> IF, Feathermoon boat, etc.) + Tram->Flight Combo!
        if transports and tm then
            for _, tr in ipairs(transports) do
                local trFac = tr.faction or 3
                if (trFac == 3 or trFac == facBit) and tr.a and tr.b and tr.a[2] == inst and tr.b[2] == inst then
                    local dirs = {
                        { side = "a", from = tr.a, to = tr.b, ride = tr.ab or 74, waitDef = tr.waitA or 68 },
                    }
                    if not tr.oneWay then
                        table.insert(dirs, { side = "b", from = tr.b, to = tr.a, ride = tr.ba or 74, waitDef = tr.waitB or 68 })
                    end

                    for _, dir in ipairs(dirs) do
                        local dFrom = math.sqrt((fx - dir.from[3])^2 + (fy - dir.from[4])^2)
                        local dTo = math.sqrt((tx - dir.to[3])^2 + (ty - dir.to[4])^2)
                        local w1 = EstimateWalkSec(dFrom)
                        local w2 = EstimateWalkSec(dTo)
                        local arrSec, _, isTimed = tm:GetNextArrival(tr.kind, tr.id, dir.side)
                        local waitSec = (isTimed and arrSec) or dir.waitDef
                        local zFrom = (type(dir.from[10]) == "number" and dir.from[10]) or (type(dir.from[10]) == "table" and dir.from[10].z) or nil
                        local zTo = (type(dir.to[10]) == "number" and dir.to[10]) or (type(dir.to[10]) == "table" and dir.to[10].z) or nil
                        local kindName = (tr.kind == "tram") and (L["TRAVEL_KIND_DEEPRUN_TRAM"] or "Deeprun Tram") or ((tr.kind == "zeppelin") and (L["TRAVEL_KIND_ZEPPELIN"] or "Zeppelin") or (L["TRAVEL_KIND_BOAT"] or "Boat"))
                        local walkLabel = (tr.kind == "tram") and string.format(L["NAV_STEP_WALK_TRAM_FMT"] or "Go to Deeprun Tram station: %s", dir.from[1])
                            or ((tr.kind == "zeppelin") and string.format(L["NAV_STEP_WALK_ZEP_FMT"] or "Go to zeppelin tower: %s", dir.from[1])
                            or string.format(L["NAV_STEP_WALK_DOCK_FMT"] or "Go to dock: %s", dir.from[1]))

                        -- 3a. Transit + Walk
                        local tot = w1 + waitSec + dir.ride + w2
                        table.insert(plans, {
                            type = "TRANSIT",
                            totalSec = tot,
                            summary = string.format("%s: %s -> %s (%s)", kindName, dir.from[1], dir.to[1], FormatTime(tot)),
                            steps = {
                                { action = "WALK", text = walkLabel, duration = w1, fromX = fx, fromY = fy, x = dir.from[3], y = dir.from[4], z = zFrom, cont = inst },
                                { action = "TRANSIT", text = string.format(L["NAV_STEP_TRANSIT_FMT"] or "Travel: %s -> %s", dir.from[1], dir.to[1]), duration = waitSec + dir.ride, kind = tr.kind, toName = dir.to[1], fromX = dir.from[3], fromY = dir.from[4], toX = dir.to[3], toY = dir.to[4], fromCont = inst, toCont = inst },
                                { action = "WALK", text = string.format(L["NAV_STEP_WALK_DEST_FMT"] or "Go to destination: %s", label or defDest), duration = w2, fromX = dir.to[3], fromY = dir.to[4], fromZ = zTo, x = tx, y = ty, cont = inst }
                            }
                        })

                        -- 3b. Transit + Flight Master Combo (e.g. Stormwind -> Deeprun Tram -> Ironforge -> Fly to Arathi / Menethil!)
                        if ft and ft.EstimateFlightDijkstra and targetFM then
                            local exitFM, distExitFM = self:FindNearestKnownFlightNode(inst, dir.to[3], dir.to[4])
                            if exitFM and exitFM.id ~= targetFM.id and distExitFM < 450 then
                                local flySec, comboHops = ft:EstimateFlightDijkstra(exitFM.id, targetFM.id)
                                if flySec and flySec > 0 then
                                    local wExit = EstimateWalkSec(distExitFM)
                                    local wFinal = EstimateWalkSec(distFromTarget)
                                    local comboTot = w1 + waitSec + dir.ride + wExit + flySec + wFinal
                                    table.insert(plans, {
                                        type = "TRANSIT_FLIGHT",
                                        totalSec = comboTot,
                                        summary = string.format("%s + %s -> %s (%s)", kindName, exitFM.name, targetFM.name, FormatTime(comboTot)),
                                        steps = {
                                            { action = "WALK", text = walkLabel, duration = w1, fromX = fx, fromY = fy, x = dir.from[3], y = dir.from[4], z = zFrom, cont = inst },
                                            { action = "TRANSIT", text = string.format(L["NAV_STEP_TRANSIT_FMT"] or "Travel: %s -> %s", dir.from[1], dir.to[1]), duration = waitSec + dir.ride, kind = tr.kind, toName = dir.to[1], fromX = dir.from[3], fromY = dir.from[4], toX = dir.to[3], toY = dir.to[4], fromCont = inst, toCont = inst },
                                            { action = "WALK", text = string.format(L["NAV_STEP_WALK_FM_FMT"] or "Go to Flight Master: %s", exitFM.name), duration = wExit, fromX = dir.to[3], fromY = dir.to[4], fromZ = zTo, x = exitFM.x, y = exitFM.y, z = exitFM.z, cont = inst },
                                            { action = "FLY", text = string.format(L["NAV_STEP_FLY_FMT"] or "Fly: %s -> %s", exitFM.name, targetFM.name), duration = flySec, originId = exitFM.id, destId = targetFM.id, hops = comboHops, toName = targetFM.name, fromX = exitFM.x, fromY = exitFM.y, toX = targetFM.x, toY = targetFM.y, fromCont = inst, toCont = inst },
                                            { action = "WALK", text = string.format(L["NAV_STEP_WALK_DEST_FMT"] or "Go to destination: %s", label or defDest), duration = wFinal, fromX = targetFM.x, fromY = targetFM.y, fromZ = targetFM.z, x = tx, y = ty, cont = inst }
                                        }
                                    })
                                end
                            end
                        end
                    end
                end
            end
        end

        -- 4. Walk-in Portals on same continent (e.g. Darnassus <-> Rut'theran Village)
        local portals = GLF.Data and GLF.Data.Portals
        if portals then
            for _, pt in ipairs(portals) do
                local ptFac = pt.faction or 3
                if (ptFac == 3 or ptFac == facBit) and pt.a and pt.b and pt.a[2] == inst and pt.b[2] == inst then
                    local dToPortal = math.sqrt((fx - pt.a[3])^2 + (fy - pt.a[4])^2)
                    local dFromExit = math.sqrt((tx - pt.b[3])^2 + (ty - pt.b[4])^2)
                    if dToPortal < gDist and dFromExit < gDist then
                        local w1 = EstimateWalkSec(dToPortal)
                        local w2 = EstimateWalkSec(dFromExit)
                        local tot = w1 + (pt.seconds or 5) + w2
                        table.insert(plans, {
                            type = "PORTAL",
                            totalSec = tot,
                            summary = string.format("Portal: %s -> %s (%s)", pt.a[1], pt.b[1], FormatTime(tot)),
                            steps = {
                                { action = "WALK", text = string.format(L["NAV_STEP_WALK_PORTAL_FMT"] or "Go to portal: %s", pt.b[1]), duration = w1, fromX = fx, fromY = fy, x = pt.a[3], y = pt.a[4], z = pt.a[6], cont = inst },
                                { action = "PORTAL", text = string.format(L["NAV_STEP_PORTAL_FMT"] or "Take portal -> %s", pt.b[1]), duration = pt.seconds or 5, toName = pt.b[1], fromX = pt.a[3], fromY = pt.a[4], toX = pt.b[3], toY = pt.b[4], fromCont = inst, toCont = inst },
                                { action = "WALK", text = string.format(L["NAV_STEP_WALK_DEST_FMT"] or "Go to destination: %s", label or defDest), duration = w2, fromX = pt.b[3], fromY = pt.b[4], fromZ = pt.b[6], x = tx, y = ty, cont = inst },
                            }
                        })
                    end
                end
            end
        end

        table.sort(plans, function(a, b) return a.totalSec < b.totalSec end)
        return plans[1], plans
    end

    -- Same continent: use our full multi-modal same-continent planner
    if pInst == destInst then
        local bestSame, allSame = FindBestSameContinentPlan(pInst, px, py, destX, destY, destName)
        for _, p in ipairs(allSame or {}) do
            table.insert(candidateRoutes, p)
        end
    end

    -- Cross-Continent Boats / Zeppelins (combining Flight/Tram to reach departure dock & Flight from arrival dock!)
    if pInst ~= destInst and transports and tm then
        for _, tr in ipairs(transports) do
            local trFac = tr.faction or 3
            if trFac == 3 or trFac == facBit then
                local crossDirs = {}
                if tr.a and tr.b and tr.a[2] == pInst and tr.b[2] == destInst then
                    table.insert(crossDirs, { side = "a", from = tr.a, to = tr.b, ride = tr.ab or 120, waitDef = tr.waitA or 90 })
                end
                if not tr.oneWay and tr.a and tr.b and tr.b[2] == pInst and tr.a[2] == destInst then
                    table.insert(crossDirs, { side = "b", from = tr.b, to = tr.a, ride = tr.ba or 120, waitDef = tr.waitB or 90 })
                end

                for _, dir in ipairs(crossDirs) do
                    local depX, depY, depZ = GetSideBoardXYZ(dir.from)
                    local arrX, arrY, arrZ = GetSideBoardXYZ(dir.to)
                    local prePlan = FindBestSameContinentPlan(pInst, px, py, depX, depY, dir.from[1], nil, depZ)
                    local postPlan = FindBestSameContinentPlan(destInst, arrX, arrY, destX, destY, destName, arrZ, nil)
                    if prePlan and postPlan then
                        local arrSec, _, isTimed = tm:GetNextArrival(tr.kind, tr.id, dir.side)
                        local waitSec = (isTimed and arrSec) or dir.waitDef
                        local totalSec = prePlan.totalSec + waitSec + dir.ride + postPlan.totalSec

                        local combinedSteps = {}
                        for _, s in ipairs(prePlan.steps) do table.insert(combinedSteps, s) end
                        table.insert(combinedSteps, {
                            action = "TRANSIT",
                            text = string.format(L["NAV_STEP_TRANSIT_FMT"] or "Travel: %s -> %s", dir.from[1], dir.to[1]),
                            duration = waitSec + dir.ride,
                            kind = tr.kind,
                            toName = dir.to[1],
                            fromX = depX, fromY = depY,
                            toX = arrX, toY = arrY,
                            fromCont = dir.from[2], toCont = dir.to[2],
                        })
                        for _, s in ipairs(postPlan.steps) do table.insert(combinedSteps, s) end

                        local kindName = (tr.kind == "zeppelin") and (L["TRAVEL_KIND_ZEPPELIN"] or "Zeppelin") or (L["TRAVEL_KIND_BOAT"] or "Boat")
                        table.insert(candidateRoutes, {
                            type = "TRANSIT",
                            totalSec = totalSec,
                            summary = string.format("%s: %s -> %s (%s)", kindName, dir.from[1], dir.to[1], FormatTime(totalSec)),
                            steps = combinedSteps,
                        })
                    end
                end
            end
        end
    end

    -- Sort non-teleport baseline candidates first so we can check minimum time savings for Hearthstone/Teleports
    local baselineBestSec = math.huge
    for _, c in ipairs(candidateRoutes) do
        if c.totalSec < baselineBestSec then baselineBestSec = c.totalSec end
    end

    -- 5. Hearthstone & Class Teleports (Mage Teleport, Shaman Astral Recall, Druid Moonglade)
    local teleports = GetAvailableTeleports(facBit)
    for _, tp in ipairs(teleports) do
        -- Never suggest teleporting/hearthstoning to a location we are already standing next to
        local alreadyAtTP = (pInst == tp.cont) and (math.sqrt((px - tp.x)^2 + (py - tp.y)^2) < 250)
        local afterPlan = nil
        if not alreadyAtTP and tp.cont == destInst then
            afterPlan = FindBestSameContinentPlan(destInst, tp.x, tp.y, destX, destY, destName)
        end
        if afterPlan then
            local tot = tp.castSec + afterPlan.totalSec
            if tot + (tp.minSavings or 30) < baselineBestSec then
                local steps = {
                    {
                        action = tp.action,
                        item = tp.item,
                        spell = tp.spell,
                        text = (tp.action == "HEARTH")
                            and string.format(L["NAV_STEP_HEARTH_FMT"] or "Use Hearthstone -> %s", tp.toName)
                            or string.format(L["NAV_STEP_TELEPORT_FMT"] or "Cast %s", tp.name),
                        duration = tp.castSec,
                        toName = tp.toName,
                        fromX = px, fromY = py,
                        toX = tp.x, toY = tp.y,
                        fromCont = pInst, toCont = tp.cont,
                    }
                }
                for _, s in ipairs(afterPlan.steps) do
                    table.insert(steps, s)
                end
                table.insert(candidateRoutes, {
                    type = tp.action,
                    totalSec = tot,
                    summary = string.format("%s (%s)", tp.name, FormatTime(tot)),
                    steps = steps,
                })
            end
        end
    end

    if #candidateRoutes == 0 then return nil end

    -- Sort candidates by total duration
    table.sort(candidateRoutes, function(a, b) return a.totalSec < b.totalSec end)
    local best = candidateRoutes[1]

    routeCache[cacheKey] = { best = best, all = candidateRoutes, at = nowT }
    return best, candidateRoutes
end

local function ResolveDungeonSearchTerms(dungeonKey)
    local terms = {}
    local raw = tostring(dungeonKey or "")
    if raw == "" then return terms, raw end

    local fullName = nil
    local upperKey = string.upper(raw)
    if GLF.Data then
        for _, list in ipairs({ GLF.Data.Dungeons, GLF.Data.Raids }) do
            if type(list) == "table" then
                for _, entry in ipairs(list) do
                    if entry.key and string.upper(entry.key) == upperKey then
                        fullName = entry.name
                        break
                    end
                end
            end
            if fullName then break end
        end
    end

    if fullName then
        table.insert(terms, fullName)
        -- Strip wing suffix after ':' or '-' (e.g. "Scarlet Monastery: Cathedral" -> "Scarlet Monastery")
        local base = string.match(fullName, "^([^:%-]+)")
        if base then
            base = string.gsub(base, "%s+$", "")
            if base ~= "" and base ~= fullName then
                table.insert(terms, base)
            end
        end
        -- Strip leading "The " (e.g. "The Deadmines" -> "Deadmines")
        local noThe = string.gsub(fullName, "^[Tt]he%s+", "")
        if noThe ~= fullName then
            table.insert(terms, noThe)
        end
    end
    table.insert(terms, raw)
    return terms, (fullName or raw)
end

function Router:RouteToDungeon(dungeonKey)
    if not dungeonKey then return false end

    local L = GLF.L or {}
    local searchTerms, displayName = ResolveDungeonSearchTerms(dungeonKey)

    -- 1. If Polestar is loaded, delegate cleanly via Polestar's official public Nav API (zero conflict!)
    if _G.Polestar and _G.Polestar.Nav and _G.Polestar.Nav.API and _G.Polestar.Nav.API.Navigate then
        -- First resolve exact target entrance coordinates from WorldMapPOIData
        local instances = GLF.WorldMapPOIData and GLF.WorldMapPOIData.instances
        local pMapID, pX, pY, pName = nil, nil, nil, displayName
        if instances then
            for _, term in ipairs(searchTerms) do
                local lTerm = string.lower(term)
                for _, instEntry in ipairs(instances) do
                    local cont, wx, wy, subList, uMap = instEntry[1], instEntry[2], instEntry[3], instEntry[4], instEntry.map
                    if subList then
                        for _, sub in ipairs(subList) do
                            local name = sub[2]
                            if name and string.find(string.lower(name), lTerm, 1, true) then
                                pName = name
                                if cont == nil and uMap and wx and wy then
                                    pMapID, pX, pY = uMap, wx, wy
                                elseif cont ~= nil and wx and wy then
                                    local contMap = (cont == 0 and 1415) or (cont == 1 and 1414) or nil
                                    if contMap then
                                        local mx, my = GetMapXYFromWorld(cont, wx, wy, contMap)
                                        if mx and my then
                                            -- Resolve zone map under continent point if available
                                            if C_Map and C_Map.GetMapInfoAtPosition then
                                                local okZ, child = pcall(C_Map.GetMapInfoAtPosition, contMap, mx, my)
                                                if okZ and child and child.mapID and child.mapID ~= contMap then
                                                    local zmx, zmy = GetMapXYFromWorld(cont, wx, wy, child.mapID)
                                                    if zmx and zmy then
                                                        pMapID, pX, pY = child.mapID, zmx, zmy
                                                    end
                                                end
                                            end
                                            if not pMapID then
                                                pMapID, pX, pY = contMap, mx, my
                                            end
                                        end
                                    end
                                end
                                break
                            end
                        end
                    end
                    if pMapID then break end
                end
                if pMapID then break end
            end
        end

        if pMapID and pX and pY then
            local ok, res = pcall(_G.Polestar.Nav.API.Navigate, "GuildLedgerForever", pMapID, pX, pY, tostring(pName) .. (L["NAV_ENTRANCE_SUFFIX"] or " (Entrance)"))
            if ok and res then
                GLF:Print("|cff38D975[Travel GPS]|r " .. string.format(L["NAV_GPS_STARTED_FMT"] or "Navigation started: |cffffffff%s|r", tostring(pName)))
                if GLF.UI and GLF.UI.NavigationHUD then
                    GLF.UI.NavigationHUD:HideHUD(true)
                end
                return true
            end
        end
    end

    -- 2. Standalone Fallback: Look up dungeon entrance in WorldMapPOIData
    local instances = GLF.WorldMapPOIData and GLF.WorldMapPOIData.instances
    if not instances then return false end

    local targetInst = nil
    for _, term in ipairs(searchTerms) do
        local lTerm = string.lower(term)
        for _, instEntry in ipairs(instances) do
            local cont = instEntry[1]
            local wx = instEntry[2]
            local wy = instEntry[3]
            local subList = instEntry[4]
            local uiMapID = instEntry.map
            if subList then
                for _, sub in ipairs(subList) do
                    local name = sub[2]
                    if name and string.find(string.lower(name), lTerm, 1, true) then
                        -- Custom WoW: Forever dungeons store { nil, mapX, mapY, subList, map = uiMapID }
                        if cont == nil and uiMapID and wx and wy and C_Map and C_Map.GetWorldPosFromMapPos then
                            local posVec = (CreateVector2D and CreateVector2D(wx, wy)) or { x = wx, y = wy }
                            local ok, resolvedCont, wPos = pcall(C_Map.GetWorldPosFromMapPos, uiMapID, posVec)
                            if ok and resolvedCont ~= nil and wPos then
                                local rwx = (wPos.GetXY and wPos:GetXY()) or wPos.x
                                local rwy = (wPos.GetXY and select(2, wPos:GetXY())) or wPos.y
                                if rwx and rwy then
                                    cont = resolvedCont
                                    wx = rwx
                                    wy = rwy
                                end
                            end
                        end
                        targetInst = { cont = cont, wx = wx, wy = wy, name = name, mapID = uiMapID }
                        break
                    end
                end
            end
            if targetInst then break end
        end
        if targetInst then break end
    end

    if not targetInst or targetInst.cont == nil then
        GLF:Print("|cffE5B842[Travel]|r " .. string.format(L["NAV_DUNGEON_NOT_FOUND_FMT"] or "Dungeon not found in map database: %s", tostring(displayName)))
        return false
    end

    local best, all = self:FindBestRoute(targetInst.cont, targetInst.wx, targetInst.wy, targetInst.name)
    if not best then
        GLF:Print("|cffE5B842[Travel]|r " .. string.format(L["NAV_NO_VALID_ROUTE_FMT"] or "No valid route found to: %s", targetInst.name))
        return false
    end

    GLF:Print("|cff38D975[Travel GPS]|r " .. string.format(L["NAV_FASTEST_ROUTE_FMT"] or "Fastest route to |cffffffff%s|r (%s)", targetInst.name, FormatTime(best.totalSec)))
    for idx, step in ipairs(best.steps) do
        GLF:Print(string.format("  |cff71D5FF%d.|r %s (%s)", idx, step.text, FormatTime(step.duration)))
    end

    -- Save active multi-leg journey so exiting Deeprun Tram / landing from Flight / stepping off Boat automatically advances to the next leg!
    -- NOTE: Do NOT call C_Map.SetUserWaypoint(best.steps[1]) here — that fires USER_WAYPOINT_UPDATED and overwrites the full journey with Step 1!
    local fullLabel = targetInst.name .. (L["NAV_ENTRANCE_SUFFIX"] or " (Entrance)")
    activeJourney = {
        destCont = targetInst.cont,
        destX = targetInst.wx,
        destY = targetInst.wy,
        destName = fullLabel,
        isDungeon = true,
        dungeonKey = dungeonKey,
        steps = best and best.steps,
    }
    SaveActiveJourney(activeJourney)

    -- Start Autonomous Visual Navigation & On-Demand Navmesh Routing in Guild Ledger
    local firstStep = best and best.steps and best.steps[1]
    self:StartStandaloneNav(targetInst.cont, targetInst.wx, targetInst.wy, fullLabel, firstStep, false, best)

    return true
end

function Router:RouteToUserWaypoint(silent, customLabel)
    local L = GLF.L or {}
    if not C_Map then
        if not silent then GLF:Print("|cffE5B842[Travel GPS]|r " .. (L["NAV_NO_CMAP"] or "C_Map API is not available on this client.")) end
        return false
    end

    local waypoint = C_Map.GetUserWaypoint and C_Map.GetUserWaypoint()
    if not waypoint then
        if not silent then
            GLF:Print("|cffE5B842[Travel GPS]|r " .. (L["NAV_NO_WAYPOINT"] or "No map pin (waypoint) set!"))
            GLF:Print(L["NAV_WAYPOINT_TIP"] or "|cffA3A3A3Tip: Hold |cff38D975Ctrl + Left-Click|r anywhere on the World Map to place a pin!|r")
        end
        return false
    end

    local uiMapID = waypoint.uiMapID
    local pos = waypoint.position
    if not uiMapID or not pos then
        if not silent then GLF:Print("|cffE5B842[Travel GPS]|r " .. (L["NAV_INVALID_WAYPOINT"] or "Invalid map pin position.")) end
        return false
    end

    local mapInfo = C_Map.GetMapInfo and C_Map.GetMapInfo(uiMapID)
    local mapName = (mapInfo and mapInfo.name) or (L["TRAVEL_DESTINATION_DEFAULT"] or "Destination")

    local cID, worldPos
    if C_Map.GetWorldPosFromMapPos then
        local ok, cont, wPos = pcall(C_Map.GetWorldPosFromMapPos, uiMapID, pos)
        if ok and cont ~= nil and wPos then
            cID = cont
            worldPos = wPos
        end
    end

    if not cID or not worldPos then
        if not silent then GLF:Print("|cffE5B842[Travel GPS]|r " .. (L["NAV_WORLD_POS_FAIL"] or "Could not calculate world coordinates for this pin.")) end
        return false
    end

    local wx, wy
    if worldPos.GetXY then
        wx, wy = worldPos:GetXY()
    else
        wx, wy = worldPos.x, worldPos.y
    end

    local posX, posY
    if pos.GetXY then
        posX, posY = pos:GetXY()
    else
        posX, posY = pos.x or 0, pos.y or 0
    end
    local destLabel = (customLabel and customLabel ~= "")
        and customLabel
        or string.format(L["NAV_PIN_LABEL_FMT"] or "Pin: %s (%.1f, %.1f)", mapName, posX * 100, posY * 100)

    -- Ignore duplicate USER_WAYPOINT_UPDATED fires for the exact same pin (e.g. OpenMap ZoneWaypoint re-set)
    if activeJourney and not activeJourney.isDungeon
        and activeJourney.destCont == cID
        and activeJourney.destX and activeJourney.destY
        and math.abs(activeJourney.destX - wx) < 3.0
        and math.abs(activeJourney.destY - wy) < 3.0
    then
        return true
    end

    local best, all = self:FindBestRoute(cID, wx, wy, destLabel)
    if not best then
        if not silent then GLF:Print("|cffE5B842[Travel GPS]|r " .. string.format(L["NAV_NO_VALID_ROUTE_FMT"] or "No valid route found to: %s", destLabel)) end
        return false
    end

    if not silent and best then
        GLF:Print("|cff38D975[Travel GPS]|r " .. string.format(L["NAV_FASTEST_WAYPOINT_FMT"] or "Fastest route to your pin: |cffffffff%s|r (%s)", destLabel, FormatTime(best.totalSec)))
        for idx, step in ipairs(best.steps) do
            GLF:Print(string.format("  |cff71D5FF%d.|r %s (%s)", idx, step.text, FormatTime(step.duration)))
        end
    end

    -- 1. If Polestar is running alongside, delegate cleanly via official Polestar.Nav.API.Navigate (0..1 fractions!)
    if _G.Polestar and _G.Polestar.Nav and _G.Polestar.Nav.API and _G.Polestar.Nav.API.Navigate then
        local ok, res = pcall(_G.Polestar.Nav.API.Navigate, "GuildLedgerForever", uiMapID, posX, posY, destLabel)
        if ok and res then
            CancelActiveSearches()
            if GLF.UI and GLF.UI.NavigationHUD then
                GLF.UI.NavigationHUD:HideHUD(true)
            end
            return true
        end
    end

    -- 2. Standalone Autonomous Visual Navigation & On-Demand Navmesh Routing
    activeJourney = {
        destCont = cID,
        destX = wx,
        destY = wy,
        destName = destLabel,
        isDungeon = false,
        steps = best and best.steps,
    }
    SaveActiveJourney(activeJourney)
    local firstStep = best and best.steps and best.steps[1]
    self:StartStandaloneNav(cID, wx, wy, destLabel, firstStep, false, best)

    return true
end

-- Resolve a guild/party member's live world position (continent, wx, wy, mapID, mx, my)
function Router:ResolveMemberWorldPos(memberName)
    if not memberName or memberName == "" then return nil end
    local shortTarget = (GLF.GetShortName and GLF:GetShortName(memberName)) or memberName:match("^([^%-]+)") or memberName

    -- 1. Check live party1..4 UnitPosition first (most accurate)
    if UnitExists and UnitName and UnitPosition then
        for i = 1, 4 do
            local u = "party" .. i
            if UnitExists(u) then
                local uName = UnitName(u)
                if uName then
                    local shortU = uName:match("^([^%-]+)") or uName
                    if shortU == shortTarget or uName == memberName then
                        local ok, x, y, _, inst = pcall(UnitPosition, u)
                        if ok and x and y and inst ~= nil then
                            local loc = GLF.LocationBridge and GLF.LocationBridge.GetMemberLocation and GLF.LocationBridge:GetMemberLocation(memberName)
                            return inst, x, y, loc and loc.mapID, loc and loc.x, loc and loc.y
                        end
                    end
                end
            end
        end
    end

    -- 2. Fallback to LocationBridge guild sync coordinates
    local lb = GLF.LocationBridge
    local loc = lb and lb.GetMemberLocation and lb:GetMemberLocation(memberName)
    if loc and loc.mapID and loc.x and loc.y and C_Map and C_Map.GetWorldPosFromMapPos then
        local vec = (CreateVector2D and CreateVector2D(loc.x, loc.y)) or { x = loc.x, y = loc.y }
        local okW, rc, wp = pcall(C_Map.GetWorldPosFromMapPos, loc.mapID, vec)
        if okW and rc ~= nil and wp then
            local wx, wy
            if wp.GetXY then
                wx, wy = wp:GetXY()
            else
                wx, wy = wp.x, wp.y
            end
            if wx and wy then
                return rc, wx, wy, loc.mapID, loc.x, loc.y
            end
        end
    end

    return nil
end

function Router:EstimateRouteToMember(memberName)
    local cont, wx, wy, mapID, mx, my = self:ResolveMemberWorldPos(memberName)
    if cont == nil or not wx or not wy then return nil end
    local best = self:FindBestRoute(cont, wx, wy, memberName)
    if not best then return nil end
    return best, cont, wx, wy, mapID, mx, my
end

function Router:RouteToMember(memberName, reasonLabel, silent)
    local L = GLF.L or {}
    local cont, wx, wy, mapID, mx, my = self:ResolveMemberWorldPos(memberName)
    if cont == nil or not wx or not wy then
        if not silent then
            GLF:Print(string.format("|cffE5B842[Travel GPS]|r %s (%s)", L["NAV_MEMBER_LOC_UNKNOWN"] or "Location not available yet for", tostring(memberName)))
        end
        return false
    end

    local fullLabel = (reasonLabel and reasonLabel ~= "")
        and string.format("%s (%s)", memberName, reasonLabel)
        or memberName

    local best = self:FindBestRoute(cont, wx, wy, fullLabel)
    if not best then
        if not silent then
            GLF:Print("|cffE5B842[Travel GPS]|r " .. string.format(L["NAV_NO_VALID_ROUTE_FMT"] or "No valid route found to: %s", fullLabel))
        end
        return false
    end

    if not silent then
        GLF:Print("|cff38D975[Travel GPS]|r " .. string.format(L["NAV_FASTEST_ROUTE_FMT"] or "Fastest route to |cffffffff%s|r (%s)", fullLabel, FormatTime(best.totalSec)))
        for idx, step in ipairs(best.steps) do
            GLF:Print(string.format("  |cff71D5FF%d.|r %s (%s)", idx, step.text, FormatTime(step.duration)))
        end
    end

    -- Delegate to Polestar if active
    if _G.Polestar and _G.Polestar.Nav and _G.Polestar.Nav.API and _G.Polestar.Nav.API.Navigate and mapID and mx and my then
        local ok, res = pcall(_G.Polestar.Nav.API.Navigate, "GuildLedgerForever", mapID, mx, my, fullLabel)
        if ok and res then
            CancelActiveSearches()
            if GLF.UI and GLF.UI.NavigationHUD then
                GLF.UI.NavigationHUD:HideHUD(true)
            end
            return true
        end
    end

    activeJourney = {
        destCont = cont,
        destX = wx,
        destY = wy,
        destName = fullLabel,
        isDungeon = false,
        steps = best and best.steps,
    }
    SaveActiveJourney(activeJourney)
    local firstStep = best and best.steps and best.steps[1]
    self:StartStandaloneNav(cont, wx, wy, fullLabel, firstStep, false, best)
    return true
end

-- Automatic Waypoint, Multi-Leg Transition & Reload Persistence Listener
local hasRestoredOnLogin = false
local wpEventFrame = CreateFrame("Frame")
wpEventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
wpEventFrame:RegisterEvent("USER_WAYPOINT_UPDATED")
wpEventFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
wpEventFrame:RegisterEvent("PLAYER_CONTROL_GAINED")
wpEventFrame:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_ENTERING_WORLD" then
        if hasRestoredOnLogin then return end
        hasRestoredOnLogin = true
        C_Timer.After(1.5, function()
            if _G.Polestar then return end
            if activeJourney then return end
            local saved = GLF and GLF.db and GLF.db.activeJourneyByChar and GLF.db.activeJourneyByChar[GetCharJourneyKey()]
            local now = GetServerTime and GetServerTime() or 0
            if saved and saved.destCont ~= nil and saved.destX and saved.destY and (now - (saved.savedAt or 0) < 7200) then
                activeJourney = {
                    destCont = saved.destCont,
                    destX = saved.destX,
                    destY = saved.destY,
                    destName = saved.destName,
                    isDungeon = saved.isDungeon,
                    dungeonKey = saved.dungeonKey,
                }
                Router:ContinueActiveJourney()
            elseif C_Map and C_Map.HasUserWaypoint and C_Map.HasUserWaypoint() then
                Router:RouteToUserWaypoint(true)
            end
        end)
    elseif event == "USER_WAYPOINT_UPDATED" then
        wpEventFrame._wpGen = (wpEventFrame._wpGen or 0) + 1
        local myWpGen = wpEventFrame._wpGen
        C_Timer.After(0.05, function()
            if wpEventFrame._wpGen ~= myWpGen then return end
            if C_Map and C_Map.HasUserWaypoint and C_Map.HasUserWaypoint() then
                if not (GLF.db and GLF.db.settings and (GLF.db.settings.navAutoPin == false or GLF.db.settings.navEnabled == false)) then
                    Router:RouteToUserWaypoint(false)
                end
            else
                -- Only clear if current journey was a waypoint journey (don't kill active Dungeon GPS!)
                if not activeJourney or not activeJourney.isDungeon then
                    Router:ClearJourney()
                    if GLF.UI and GLF.UI.NavigationHUD then
                        GLF.UI.NavigationHUD:HideHUD(true)
                    end
                    if _G.Polestar and _G.Polestar.Nav and _G.Polestar.Nav.ClearTarget then
                        pcall(_G.Polestar.Nav.ClearTarget)
                    end
                end
            end
        end)
    elseif event == "ZONE_CHANGED_NEW_AREA" or event == "PLAYER_CONTROL_GAINED" then
        -- Automatically advance to the next leg after exiting Deeprun Tram, stepping off a boat/zeppelin, or landing from a flight!
        C_Timer.After(0.9, function()
            if activeJourney then
                Router:ContinueActiveJourney()
            elseif not _G.Polestar and C_Map and C_Map.HasUserWaypoint and C_Map.HasUserWaypoint() then
                Router:RouteToUserWaypoint(true)
            end
        end)
    end
end)

-- ============================================================================
-- Conflict-Free /way Slash Command (claimed only if neither TomTom nor Polestar claims /way)
-- Supports: /way 42.5 68.1 [title], /way #1429 42 68 [title], /way Elwynn Forest 42 68 [title], /way reset
-- ============================================================================
local zoneNameToMapID = nil
local function ResolveZoneMapID(zoneQuery)
    if not zoneQuery or zoneQuery == "" or not (C_Map and C_Map.GetMapInfo) then return nil end
    local numId = string.match(zoneQuery, "^#(%d+)$")
    if numId then return tonumber(numId) end

    if not zoneNameToMapID then
        zoneNameToMapID = {}
        -- Scan Classic & Forever UI map IDs (zones & cities)
        local ranges = { { 1411, 1460 }, { 2480, 2560 } }
        for _, r in ipairs(ranges) do
            for id = r[1], r[2] do
                local ok, info = pcall(C_Map.GetMapInfo, id)
                if ok and info and info.name and info.name ~= "" then
                    zoneNameToMapID[string.lower(info.name)] = id
                end
            end
        end
    end

    local lq = string.lower(zoneQuery)
    if zoneNameToMapID[lq] then return zoneNameToMapID[lq] end
    for name, id in pairs(zoneNameToMapID) do
        if string.find(name, lq, 1, true) then
            return id
        end
    end
    return nil
end

function Router:HandleWayCommand(msg)
    local L = GLF.L or {}
    msg = (msg or ""):match("^%s*(.-)%s*$")
    if msg == "" then
        GLF:Print("|cff38D975[Travel GPS]|r " .. (L["NAV_WAY_USAGE"] or "Usage: /way [zone | #mapID] <x> <y> [title] or /way reset"))
        return
    end

    local low = string.lower(msg)
    if low == "reset" or low == "clear" or low == "stop" then
        self:ClearJourney()
        if GLF.UI and GLF.UI.NavigationHUD then
            GLF.UI.NavigationHUD:HideHUD(true)
        end
        if C_Map and C_Map.ClearUserWaypoint then
            pcall(C_Map.ClearUserWaypoint)
        end
        GLF:Print("|cff38D975[Travel GPS]|r " .. (L["NAV_WAY_CLEARED"] or "Active GPS route cleared."))
        return
    end

    -- Normalize comma separators between coords (e.g. "42.5, 68.1" -> "42.5 68.1")
    local cleaned = string.gsub(msg, "(%d),(%s+)", "%1%2")
    local tokens = {}
    for tok in string.gmatch(cleaned, "%S+") do
        tokens[#tokens + 1] = tok
    end

    -- Find first pair of numeric coordinates (x, y in 0..100)
    local xIdx, xVal, yVal = nil, nil, nil
    for i = 1, #tokens - 1 do
        local a = tonumber((string.gsub(tokens[i], ",", ".")))
        local b = tonumber((string.gsub(tokens[i + 1], ",", ".")))
        if a and b and a >= 0 and a <= 100 and b >= 0 and b <= 100 then
            xIdx, xVal, yVal = i, a, b
            break
        end
    end

    if not xIdx then
        GLF:Print("|cffE5B842[Travel GPS]|r " .. (L["NAV_WAY_USAGE"] or "Usage: /way [zone | #mapID] <x> <y> [title] or /way reset"))
        return
    end

    local uiMapID = nil
    if xIdx > 1 then
        local zoneStr = table.concat(tokens, " ", 1, xIdx - 1)
        uiMapID = ResolveZoneMapID(zoneStr)
        if not uiMapID then
            GLF:Print("|cffE5B842[Travel GPS]|r " .. string.format(L["NAV_WAY_ZONE_NOT_FOUND_FMT"] or "Zone not found: %s", zoneStr))
            return
        end
    else
        uiMapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    end

    if not uiMapID or not (C_Map and C_Map.GetWorldPosFromMapPos) then
        GLF:Print("|cffE5B842[Travel GPS]|r " .. (L["NAV_WORLD_POS_FAIL"] or "Could not calculate world coordinates."))
        return
    end

    local nx, ny = xVal / 100, yVal / 100
    local posVec = (CreateVector2D and CreateVector2D(nx, ny)) or { x = nx, y = ny }
    local ok, cID, wPos = pcall(C_Map.GetWorldPosFromMapPos, uiMapID, posVec)
    if not ok or cID == nil or not wPos then
        GLF:Print("|cffE5B842[Travel GPS]|r " .. (L["NAV_WORLD_POS_FAIL"] or "Could not calculate world coordinates."))
        return
    end

    local wx = (wPos.GetXY and wPos:GetXY()) or wPos.x
    local wy = (wPos.GetXY and select(2, wPos:GetXY())) or wPos.y
    local mapInfo = C_Map.GetMapInfo and C_Map.GetMapInfo(uiMapID)
    local mapName = (mapInfo and mapInfo.name) or "Map"
    local customTitle = (xIdx + 2 <= #tokens) and table.concat(tokens, " ", xIdx + 2) or nil
    local destLabel = customTitle
        and string.format("%s (%s %.1f, %.1f)", customTitle, mapName, xVal, yVal)
        or string.format(L["NAV_PIN_LABEL_FMT"] or "Pin: %s (%.1f, %.1f)", mapName, xVal, yVal)

    local best = self:FindBestRoute(cID, wx, wy, destLabel)
    if not best then
        GLF:Print("|cffE5B842[Travel GPS]|r " .. string.format(L["NAV_NO_VALID_ROUTE_FMT"] or "No valid route found to: %s", destLabel))
        return
    end

    GLF:Print("|cff38D975[Travel GPS]|r " .. string.format(L["NAV_FASTEST_WAYPOINT_FMT"] or "Fastest route: |cffffffff%s|r (%s)", destLabel, FormatTime(best.totalSec)))
    for idx, step in ipairs(best.steps) do
        GLF:Print(string.format("  |cff71D5FF%d.|r %s (%s)", idx, step.text, FormatTime(step.duration)))
    end

    activeJourney = {
        destCont = cID,
        destX = wx,
        destY = wy,
        destName = destLabel,
        isDungeon = false,
        steps = best.steps,
    }
    SaveActiveJourney(activeJourney)
    self:StartStandaloneNav(cID, wx, wy, destLabel, best.steps[1], false, best)
end

local wayInitFrame = CreateFrame("Frame")
wayInitFrame:RegisterEvent("PLAYER_LOGIN")
wayInitFrame:SetScript("OnEvent", function()
    -- Always provide /glfway; claim /way ONLY when neither TomTom, Polestar, nor another addon has claimed it
    SLASH_GLFWAY1 = "/glfway"
    local wayClaimed = (_G.TomTom ~= nil) or (_G.Polestar ~= nil)
    if not wayClaimed then
        for k, v in pairs(_G) do
            if type(k) == "string" and string.sub(k, 1, 6) == "SLASH_" and type(v) == "string" and string.lower(v) == "/way" then
                wayClaimed = true
                break
            end
        end
    end
    if not wayClaimed and not (GLF.db and GLF.db.settings and GLF.db.settings.navWayCommand == false) then
        SLASH_GLFWAY2 = "/way"
    end
    SlashCmdList["GLFWAY"] = function(msg)
        if GLF.db and GLF.db.settings and GLF.db.settings.navWayCommand == false then
            return
        end
        Router:HandleWayCommand(msg)
    end
end)
