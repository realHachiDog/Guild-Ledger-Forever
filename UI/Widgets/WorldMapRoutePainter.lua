-- ============================================================================
-- Guild Ledger: Forever - WorldMap & Minimap Route Painter
-- High-performance, zero-leak vector route renderer for WorldMap & Minimap
-- ============================================================================

local GLF = GuildLedgerForever
if not GLF then return end

GLF.UI = GLF.UI or {}
local RoutePainter = {}
GLF.UI.RoutePainter = RoutePainter

local linePool = {}
local outlinePool = {}
local jointPool = {}
local minimapDots = {}
local mmLinePool = {}
local mmOutlinePool = {}
local destRing = nil
local lastLineCount = 0
local lastJointCount = 0
local lastDotCount = 0
local lastMMLineCount = 0
local MAX_MINIMAP_LINES = 80

local activePoints = nil
local activeLegs = nil -- { { kind = "walk"|"transit"|"flight", active = bool, continent = cID, points = {...} }, ... }
local partyRoutes = {} -- array of { name, r, g, b, continent, points = {...} }
local partyRouteCache = {} -- memberName -> { mx, my, destKey, points, at }
local focusedMemberRoute = nil -- temporary single-member route shown when clicking a member's ETA in LFG (cleared on map close)
local lastPartyRefresh = 0
local activeContinent = nil
local activeLabel = nil
local activeStartIdx = 1
local activeProjX = nil
local activeProjY = nil

local overlayFrame = nil
local minimapOverlay = nil
local mmDirty = true

-- Visual Constants (Polestar-grade feathered Cyan Core with soft Dark Shadow Halo)
local MEDIA = "Interface\\AddOns\\GuildLedgerForever\\Media\\Nav\\"
local COLOR_CORE_R, COLOR_CORE_G, COLOR_CORE_B, COLOR_CORE_A = 0.05, 0.92, 1.0, 0.96
local COLOR_SHADOW_R, COLOR_SHADOW_G, COLOR_SHADOW_B, COLOR_SHADOW_A = 0.02, 0.05, 0.10, 0.85
local LINE_THICKNESS = 4.2
local OUTLINE_THICKNESS = 8.0
local MAX_WORLD_SEGMENTS = 260
local MAX_MINIMAP_DOTS = 72
local MINIMAP_DOT_SPACING = 14 -- world yards between trail dots

local OUTDOOR_DIAMETER = { [0] = 466 + 2 / 3, 400, 333 + 1 / 3, 266 + 2 / 3, 200, 133 + 1 / 3 }
local INDOOR_DIAMETER = { [0] = 300, 240, 180, 120, 80, 50 }

local sqrt = math.sqrt
local cos, sin, abs = math.cos, math.sin, math.abs

-- Cached map bounds: uiMapID -> { c, top, left, invW, invH } or false
local liveBounds = {}
local function GetMapBounds(uiMapID)
    local b = liveBounds[uiMapID]
    if b ~= nil then return b or nil end

    if C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
        local ok1, c1, pos1 = pcall(C_Map.GetWorldPosFromMapPos, uiMapID, CreateVector2D(0, 0))
        local ok2, c2, pos2 = pcall(C_Map.GetWorldPosFromMapPos, uiMapID, CreateVector2D(1, 1))
        if ok1 and ok2 and c1 and c1 == c2 and pos1 and pos2 then
            local top = pos1.x or (pos1.GetXY and pos1:GetXY())
            local left = pos1.y or (pos1.GetXY and select(2, pos1:GetXY()))
            local bottom = pos2.x or (pos2.GetXY and pos2:GetXY())
            local right = pos2.y or (pos2.GetXY and select(2, pos2:GetXY()))
            if top and left and bottom and right and top ~= bottom and left ~= right then
                b = {
                    c = c1,
                    top = top,
                    left = left,
                    invW = 1 / (right - left),
                    invH = 1 / (bottom - top),
                }
                liveBounds[uiMapID] = b
                return b
            end
        end
    end

    liveBounds[uiMapID] = false
    return nil
end

local function GetMinimapViewRadius()
    if C_Minimap and C_Minimap.GetViewRadius then
        local r = C_Minimap.GetViewRadius()
        if type(r) == "number" and r > 0 then return r end
    end
    local zoom = (Minimap and Minimap.GetZoom and Minimap:GetZoom()) or 0
    local indoors = IsIndoors and IsIndoors()
    local d = (indoors and INDOOR_DIAMETER or OUTDOOR_DIAMETER)[zoom] or OUTDOOR_DIAMETER[0]
    return d * 0.5
end

-- Check if OpenMap's stitched world map is currently active
local function GetActiveOpenMap()
    local O = _G.OpenMapAPI
    if type(O) ~= "table" or type(O.CanvasFromWorldPos) ~= "function" or type(O.IsStitched) ~= "function" then
        return nil
    end
    local ok, stitched = pcall(O.IsStitched)
    if ok and stitched then
        return O
    end
    return nil
end

-- Compute the proper FrameLevel so the route line ALWAYS renders above Blizzard map tiles & OpenMap art
local function ComputeOverlayFrameLevel(canvas, openMapAPI)
    local level = (canvas.GetFrameLevel and canvas:GetFrameLevel() or 1) + 50
    if WorldMapFrame and WorldMapFrame.GetPinFrameLevelsManager then
        local mgr = WorldMapFrame:GetPinFrameLevelsManager()
        if mgr and mgr.GetValidFrameLevel then
            local ok, lvl = pcall(mgr.GetValidFrameLevel, mgr, "PIN_FRAME_LEVEL_QUEST_BLOB")
            if ok and type(lvl) == "number" and lvl > level then
                level = lvl
            end
        end
    end
    if openMapAPI then
        local artTop = openMapAPI.ArtTopLevel
        if type(artTop) == "function" then
            local ok, v = pcall(artTop)
            artTop = ok and v or nil
        end
        if type(artTop) == "number" and (artTop + 5) > level then
            level = artTop + 5
        end
    end
    return level
end

-- O(1) indexed line accessor using Polestar's feathered line-soft.tga (zero scanning, zero leaks)
local function GetLinePair(parent, idx)
    local outline = outlinePool[idx]
    if not outline then
        outline = parent:CreateLine(nil, "ARTWORK", nil, -1)
        outline:SetTexture(MEDIA .. "line-soft")
        outline:SetVertexColor(COLOR_SHADOW_R, COLOR_SHADOW_G, COLOR_SHADOW_B, COLOR_SHADOW_A)
        outline:SetThickness(OUTLINE_THICKNESS)
        outlinePool[idx] = outline
    end

    local line = linePool[idx]
    if not line then
        line = parent:CreateLine(nil, "ARTWORK", nil, 1)
        line:SetTexture(MEDIA .. "line-soft")
        line:SetVertexColor(COLOR_CORE_R, COLOR_CORE_G, COLOR_CORE_B, COLOR_CORE_A)
        line:SetThickness(LINE_THICKNESS)
        linePool[idx] = line
    end

    return outline, line
end

-- O(1) indexed smooth round joint dot so corners connect seamlessly without notches
local function GetJointDot(parent, idx)
    local dot = jointPool[idx]
    if not dot then
        dot = parent:CreateTexture(nil, "ARTWORK", nil, 2)
        dot:SetTexture(MEDIA .. "glow")
        dot:SetVertexColor(COLOR_CORE_R, COLOR_CORE_G, COLOR_CORE_B, COLOR_CORE_A)
        jointPool[idx] = dot
    end
    return dot
end

-- O(1) indexed minimap dot accessor (zero scanning, zero leaks)
local function GetMinimapDot(parent, idx)
    local dot = minimapDots[idx]
    if not dot then
        dot = parent:CreateTexture(nil, "OVERLAY")
        dot:SetSize(6, 6)
        dot:SetTexture(MEDIA .. "glow")
        dot:SetVertexColor(COLOR_CORE_R, COLOR_CORE_G, COLOR_CORE_B, 0.92)
        minimapDots[idx] = dot
    end
    return dot
end

local function HideWorldLines(fromIdx, fromJointIdx)
    if fromIdx <= lastLineCount then
        for i = fromIdx, lastLineCount do
            if linePool[i] then linePool[i]:Hide() end
            if outlinePool[i] then outlinePool[i]:Hide() end
        end
    end
    lastLineCount = fromIdx - 1

    fromJointIdx = fromJointIdx or 1
    if fromJointIdx <= lastJointCount then
        for i = fromJointIdx, lastJointCount do
            if jointPool[i] then jointPool[i]:Hide() end
        end
    end
    lastJointCount = fromJointIdx - 1

    if fromIdx == 1 and destRing then
        destRing:Hide()
    end
end

local function HideMinimapDots(fromIdx)
    if fromIdx <= lastDotCount then
        for i = fromIdx, lastDotCount do
            if minimapDots[i] then minimapDots[i]:Hide() end
        end
    end
    lastDotCount = fromIdx - 1
end

local function GetCanvasOverlay()
    if overlayFrame then
        return overlayFrame
    end
    if not WorldMapFrame or not WorldMapFrame.GetCanvas then return nil end

    local canvas = WorldMapFrame:GetCanvas()
    if not canvas then return nil end

    -- Create anonymous frame with nil parent first, then SetParent (Polestar MapCanvas pattern:
    -- avoids tainting Forever's Gamepad SmartNavigation scanner; never write smartNavigation* keys!)
    overlayFrame = CreateFrame("Frame", nil, nil)
    overlayFrame:SetParent(canvas)
    overlayFrame:SetAllPoints(canvas)
    overlayFrame:SetFrameLevel(canvas:GetFrameLevel() + 5)
    overlayFrame:EnableMouse(false)
    overlayFrame:Hide()

    local lastMapID = nil
    local lastCanvasW = 0
    local lastCanvasH = 0
    local lastScale = 0
    local lastStitched = false
    local lastStartIdx = 0
    local throttle = 0

    overlayFrame:SetScript("OnUpdate", function(self, elapsed)
        local hasOwn = (activeLegs and #activeLegs > 0) or (activePoints and #activePoints >= 2)
        local hasParty = (partyRoutes and #partyRoutes > 0) and not (GLF and GLF.db and GLF.db.showPartyRoutes == false)
        local hasFocused = (focusedMemberRoute ~= nil and focusedMemberRoute.legs and #focusedMemberRoute.legs > 0)
        if not hasOwn and not hasParty and not hasFocused then
            return
        end
        throttle = throttle + elapsed
        if throttle < 0.08 then return end
        throttle = 0

        local curMapID = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
        local curW = canvas:GetWidth() or 0
        local curH = canvas:GetHeight() or 0
        local curScale = (WorldMapFrame.GetCanvasScale and WorldMapFrame:GetCanvasScale()) or 1
        local curStitched = GetActiveOpenMap() ~= nil
        if curMapID ~= lastMapID
            or curW ~= lastCanvasW
            or curH ~= lastCanvasH
            or curScale ~= lastScale
            or curStitched ~= lastStitched
            or activeStartIdx ~= lastStartIdx
            or RoutePainter.needsRedraw
        then
            lastMapID = curMapID
            lastCanvasW = curW
            lastCanvasH = curH
            lastScale = curScale
            lastStitched = curStitched
            lastStartIdx = activeStartIdx
            RoutePainter.needsRedraw = false
            RoutePainter:RedrawWorldMap()
        end
    end)

    if WorldMapFrame and WorldMapFrame.HookScript then
        WorldMapFrame:HookScript("OnShow", function()
            local hasOwn = (activeLegs and #activeLegs > 0) or (activePoints and #activePoints >= 2)
            local showParty = not (GLF and GLF.db and GLF.db.showPartyRoutes == false)
            local hasFocused = (focusedMemberRoute ~= nil and focusedMemberRoute.legs and #focusedMemberRoute.legs > 0)
            if hasOwn or showParty or hasFocused then
                if overlayFrame then overlayFrame:Show() end
                RoutePainter.needsRedraw = true
                RoutePainter:RedrawWorldMap()
            end
        end)
        WorldMapFrame:HookScript("OnHide", function()
            RoutePainter:ClearFocusedMemberRoute()
        end)
    end

    return overlayFrame
end

local function GetMinimapOverlay()
    if minimapOverlay then
        return minimapOverlay
    end
    if not Minimap then return nil end

    minimapOverlay = CreateFrame("Frame", nil, nil)
    minimapOverlay:SetParent(Minimap)
    minimapOverlay:SetAllPoints(Minimap)
    minimapOverlay:SetFrameLevel(Minimap:GetFrameLevel() + 5)
    minimapOverlay:EnableMouse(false)
    minimapOverlay:Hide()

    local lastPX, lastPY = 0, 0
    local lastFacing = 0
    local lastZoom = -1
    local throttle = 0

    minimapOverlay:SetScript("OnUpdate", function(self, elapsed)
        if not activePoints or #activePoints < 2 then return end
        throttle = throttle + elapsed
        if throttle < 0.05 then return end
        throttle = 0

        local px, py, _, inst
        if UnitPosition then
            local ok, x, y, _, c = pcall(UnitPosition, "player")
            if ok and x and y then
                px, py, inst = x, y, c
            end
        end
        if not px or inst ~= activeContinent then
            if lastDotCount > 0 then HideMinimapDots(1) end
            return
        end

        local isRotating = GetCVar and GetCVar("rotateMinimap") == "1"
        local facing = (isRotating and GetPlayerFacing and GetPlayerFacing()) or 0
        local zoom = (Minimap.GetZoom and Minimap:GetZoom()) or 0

        -- Idle zero-work check: only redraw if player moved, turned (rotating minimap), zoomed, or route updated
        if not mmDirty
            and abs(px - lastPX) < 0.4
            and abs(py - lastPY) < 0.4
            and abs(facing - lastFacing) < 0.01
            and zoom == lastZoom
        then
            return
        end

        lastPX, lastPY, lastFacing, lastZoom = px, py, facing, zoom
        mmDirty = false
        RoutePainter:RedrawMinimap(px, py, isRotating, facing)
    end)

    return minimapOverlay
end

function RoutePainter:SetRoute(points, continentID, label)
    if not points or #points < 2 then
        self:ClearRoute()
        return
    end

    activePoints = points
    activeLegs = {
        { kind = "walk", active = true, continent = continentID, points = points }
    }
    activeContinent = continentID
    activeLabel = label
    activeStartIdx = 1
    activeProjX = nil
    activeProjY = nil
    self.needsRedraw = true
    mmDirty = true

    local parent = GetCanvasOverlay()
    if parent then parent:Show() end

    local mmParent = GetMinimapOverlay()
    if mmParent then mmParent:Show() end

    if WorldMapFrame and WorldMapFrame:IsShown() then
        self:RedrawWorldMap()
    end
end

-- Chaikin corner-cutting subdivision to turn sharp flight-track kinks into silky-smooth arcs
-- Preserves exact start & end Flight Master endpoints; runs once per route (< 0.1 ms).
local function SmoothFlightPoints(pts, passes)
    if not pts or #pts < 3 then return pts end
    local curr = pts
    local numPasses = passes or 2
    for _ = 1, numPasses do
        if #curr >= 80 then break end
        local nextPts = {}
        local n = #curr
        nextPts[1] = curr[1]
        for i = 1, n - 1 do
            local a = curr[i]
            local b = curr[i + 1]
            local ax, ay = a.x or a[1], a.y or a[2]
            local bx, by = b.x or b[1], b.y or b[2]
            if ax and ay and bx and by then
                nextPts[#nextPts + 1] = { 0.75 * ax + 0.25 * bx, 0.75 * ay + 0.25 * by }
                nextPts[#nextPts + 1] = { 0.25 * ax + 0.75 * bx, 0.25 * ay + 0.75 * by }
            end
        end
        nextPts[#nextPts + 1] = curr[n]
        curr = nextPts
    end
    return curr
end

-- Multi-leg route renderer (Polestar-style: active walk + transit/flight line + destination walk)
function RoutePainter:SetMultiLegRoute(legs, continentID, label)
    if not legs or #legs == 0 then
        self:ClearRoute()
        return
    end

    for _, leg in ipairs(legs) do
        if leg.kind == "flight" and leg.points and #leg.points >= 3 and not leg._smoothed then
            leg.points = SmoothFlightPoints(leg.points, 2)
            leg._smoothed = true
        end
    end

    activeLegs = legs
    activePoints = legs[1] and legs[1].points or nil
    activeContinent = continentID or (legs[1] and legs[1].continent)
    activeLabel = label
    activeStartIdx = 1
    activeProjX = nil
    activeProjY = nil
    self.needsRedraw = true
    mmDirty = true

    local parent = GetCanvasOverlay()
    if parent then parent:Show() end

    local mmParent = GetMinimapOverlay()
    if mmParent then mmParent:Show() end

    if WorldMapFrame and WorldMapFrame:IsShown() then
        self:RedrawWorldMap()
    end
end

function RoutePainter:UpdateLegPoints(legIndex, points)
    if not activeLegs or not activeLegs[legIndex] or not points or #points < 2 then return end
    activeLegs[legIndex].points = points
    if legIndex == 1 then
        activePoints = points
        activeStartIdx = 1
        activeProjX = nil
        activeProjY = nil
        mmDirty = true
    end
    self.needsRedraw = true
    if WorldMapFrame and WorldMapFrame:IsShown() then
        self:RedrawWorldMap()
    end
end

-- Called by NavigationHUD as the player progresses along the path so passed segments disappear
function RoutePainter:SetProgress(segIdx, projX, projY)
    if not activePoints then return end
    segIdx = segIdx or 1
    if segIdx ~= activeStartIdx then
        activeStartIdx = segIdx
        self.needsRedraw = true
        mmDirty = true
    end
    activeProjX = projX
    activeProjY = projY
end

function RoutePainter:ClearRoute()
    activePoints = nil
    activeLegs = nil
    activeContinent = nil
    activeLabel = nil
    activeStartIdx = 1
    activeProjX = nil
    activeProjY = nil
    self.needsRedraw = false
    mmDirty = false

    HideWorldLines(1)
    HideMinimapDots(1)
    if lastMMLineCount and lastMMLineCount > 0 then
        for i = 1, lastMMLineCount do
            if mmLinePool[i] then mmLinePool[i]:Hide() end
            if mmOutlinePool[i] then mmOutlinePool[i]:Hide() end
        end
        lastMMLineCount = 0
    end

    local hasParty = (partyRoutes and #partyRoutes > 0) and not (GLF and GLF.db and GLF.db.showPartyRoutes == false)
    local hasFocused = (focusedMemberRoute ~= nil and focusedMemberRoute.legs and #focusedMemberRoute.legs > 0)
    if hasParty or hasFocused then
        self.needsRedraw = true
        if WorldMapFrame and WorldMapFrame:IsShown() then
            self:RedrawWorldMap()
        end
    else
        HideWorldLines(1)
        if overlayFrame then overlayFrame:Hide() end
    end
    if minimapOverlay then minimapOverlay:Hide() end
end

-- Liang-Barsky line clipping to rectangle [minX..maxX, minY..maxY]
-- Ensures long transit/flight/walk segments (e.g. Stormwind -> Ironforge Deeprun Tram) draw cleanly
-- right up to the map border even when zoomed into a single zone!
local function ClipSegmentToRect(x1, y1, x2, y2, minX, maxX, minY, maxY)
    local dx, dy = x2 - x1, y2 - y1
    local t0, t1 = 0, 1
    local p, q
    for edge = 1, 4 do
        if edge == 1 then p, q = -dx, x1 - minX
        elseif edge == 2 then p, q = dx, maxX - x1
        elseif edge == 3 then p, q = -dy, y1 - minY
        else p, q = dy, maxY - y1 end
        if p == 0 then
            if q < 0 then return nil end
        else
            local r = q / p
            if p < 0 then
                if r > t1 then return nil end
                if r > t0 then t0 = r end
            else
                if r < t0 then return nil end
                if r < t1 then t1 = r end
            end
        end
    end
    return x1 + t0 * dx, y1 + t0 * dy, x1 + t1 * dx, y1 + t1 * dy
end

local function RGBToHSV(r, g, b)
    local maxC = math.max(r, g, b)
    local minC = math.min(r, g, b)
    local d = maxC - minC
    local h = 0
    if d > 1e-5 then
        if maxC == r then
            h = ((g - b) / d) % 6
        elseif maxC == g then
            h = (b - r) / d + 2
        else
            h = (r - g) / d + 4
        end
        h = h / 6
    end
    local s = (maxC > 1e-5) and (d / maxC) or 0
    return h, s, maxC
end

local function HSVToRGB(h, s, v)
    h = h % 1
    local i = math.floor(h * 6)
    local f = h * 6 - i
    local p = v * (1 - s)
    local q = v * (1 - f * s)
    local t = v * (1 - (1 - f) * s)
    local m = i % 6
    if m == 0 then return v, t, p
    elseif m == 1 then return q, v, p
    elseif m == 2 then return p, v, t
    elseif m == 3 then return p, q, v
    elseif m == 4 then return t, p, v
    else return v, p, q end
end

local function ShiftClassShade(r, g, b, dupIdx)
    if not dupIdx or dupIdx <= 1 then return r, g, b end
    local h, s, v = RGBToHSV(r, g, b)
    -- Handle near-white classes (e.g. Priest) by tinting subtly so duplicates stay distinct
    if s < 0.12 then
        if dupIdx == 2 then return 0.78, 0.88, 1.0
        elseif dupIdx == 3 then return 1.0, 0.92, 0.74
        else return 0.86, 0.78, 1.0 end
    end
    if dupIdx == 2 then
        h = (h + 0.075) % 1
        s = math.max(0.35, s * 0.84)
        v = math.min(1.0, v * 1.12)
    elseif dupIdx == 3 then
        h = (h - 0.075) % 1
        s = math.min(1.0, s * 1.08)
        v = math.max(0.48, v * 0.82)
    else
        h = (h + 0.14) % 1
        v = math.min(1.0, v * 1.06)
    end
    return HSVToRGB(h, s, v)
end

local function ResolveMemberClassColor(classFile, memberName, dupIdx)
    local cf = nil
    if type(classFile) == "string" and classFile ~= "" then
        cf = string.upper(classFile):gsub("%s+", "")
    end

    if not cf and memberName then
        local shortTarget = (GLF.GetShortName and GLF:GetShortName(memberName)) or memberName:match("^([^%-]+)") or memberName
        local units = { "player", "party1", "party2", "party3", "party4" }
        for _, u in ipairs(units) do
            if UnitExists and UnitExists(u) then
                local uName = UnitName and UnitName(u)
                if uName then
                    local shortU = uName:match("^([^%-]+)") or uName
                    if shortU == shortTarget or uName == memberName then
                        if UnitClass then
                            local _, uClass = UnitClass(u)
                            if type(uClass) == "string" and uClass ~= "" then
                                cf = string.upper(uClass):gsub("%s+", "")
                            end
                        end
                        break
                    end
                end
            end
        end
        if not cf and GLF.GetGuildDB then
            local gdb = GLF:GetGuildDB()
            local roster = gdb and gdb.roster
            local rec = roster and (roster[memberName] or roster[shortTarget])
            if rec and type(rec.class) == "string" and rec.class ~= "" then
                cf = string.upper(rec.class):gsub("%s+", "")
            end
        end
    end

    local colors = CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS
    if cf and colors and colors[cf] then
        local c = colors[cf]
        local r, g, b = ShiftClassShade(c.r, c.g, c.b, dupIdx)
        return r, g, b, cf
    end
    local r, g, b = ShiftClassShade(0.72, 0.85, 1.0, dupIdx)
    return r, g, b, cf
end

local partyLegCache = {}    -- segKey -> { points = ..., at = GetTime() }
local partyLegInFlight = {} -- segKey -> { callbacks = { fn1, fn2, ... } }
local activePartyJobs = 0
local partyRushActive = false

local function GetLegCacheKey(cont, fx, fy, tx, ty)
    return string.format("%d:%d:%d:%d:%d",
        cont,
        math.floor(fx / 60 + 0.5),
        math.floor(fy / 60 + 0.5),
        math.floor(tx / 60 + 0.5),
        math.floor(ty / 60 + 0.5)
    )
end

local function SetPartyRush(enable)
    local nav = GLF.Modules and GLF.Modules.NavEngine
    if not (nav and nav.Rush) then return end
    if enable and not partyRushActive then
        partyRushActive = true
        pcall(nav.Rush, nav, true)
    elseif not enable and partyRushActive then
        partyRushActive = false
        pcall(nav.Rush, nav, false)
    end
end

local function MakePartyWalkLeg(cont, fx, fy, tx, ty)
    local now = GetTime and GetTime() or 0
    local segKey = GetLegCacheKey(cont, fx, fy, tx, ty)
    local cached = partyLegCache[segKey]
    if cached and cached.points and #cached.points >= 2 and (now - (cached.at or 0)) < 120 then
        return {
            kind = "party",
            continent = cont,
            fromX = fx, fromY = fy,
            toX = tx, toY = ty,
            segKey = segKey,
            points = cached.points,
            ready = true,
        }
    end
    local dist = sqrt((fx - tx)^2 + (fy - ty)^2)
    if dist <= 45 then
        return {
            kind = "party",
            continent = cont,
            fromX = fx, fromY = fy,
            toX = tx, toY = ty,
            segKey = segKey,
            points = { { x = fx, y = fy }, { x = tx, y = ty } },
            ready = true,
        }
    end
    return {
        kind = "party",
        continent = cont,
        fromX = fx, fromY = fy,
        toX = tx, toY = ty,
        segKey = segKey,
        points = nil,
        ready = false,
    }
end

local function BuildMemberRouteLegs(mCont, mx, my, destCont, destX, destY)
    if mCont == destCont then
        return { MakePartyWalkLeg(mCont, mx, my, destX, destY) }
    end

    -- Cross-continent: everyone knows public boats / zeppelins / airships!
    local transports = GLF.Data and GLF.Data.Transports
    if not transports then return nil end

    local pFac = (UnitFactionGroup and UnitFactionGroup("player") == "Horde") and 2 or 1
    local bestScore = math.huge
    local bestDep, bestArr = nil, nil

    for _, t in ipairs(transports) do
        local fac = t.faction or 3
        if (fac == 3 or fac == pFac) and t.a and t.b then
            -- Direction A -> B
            if t.a[2] == mCont and t.b[2] == destCont then
                local d1 = sqrt((mx - t.a[3])^2 + (my - t.a[4])^2)
                local d2 = sqrt((t.b[3] - destX)^2 + (t.b[4] - destY)^2)
                local score = (d1 + d2) / 14 + (t.ab or 95) + (t.waitA or 120) * 0.5
                if score < bestScore then
                    bestScore = score
                    bestDep = { c = t.a[2], x = t.a[3], y = t.a[4] }
                    bestArr = { c = t.b[2], x = t.b[3], y = t.b[4] }
                end
            end
            -- Direction B -> A (if bidirectional)
            if not t.oneWay and t.b[2] == mCont and t.a[2] == destCont then
                local d1 = sqrt((mx - t.b[3])^2 + (my - t.b[4])^2)
                local d2 = sqrt((t.a[3] - destX)^2 + (t.a[4] - destY)^2)
                local score = (d1 + d2) / 14 + (t.ba or t.ab or 95) + (t.waitB or t.waitA or 120) * 0.5
                if score < bestScore then
                    bestScore = score
                    bestDep = { c = t.b[2], x = t.b[3], y = t.b[4] }
                    bestArr = { c = t.a[2], x = t.a[3], y = t.a[4] }
                end
            end
        end
    end

    if not bestDep or not bestArr then return nil end

    return {
        MakePartyWalkLeg(bestDep.c, mx, my, bestDep.x, bestDep.y),
        {
            kind = "party_transit",
            fromCont = bestDep.c, fromX = bestDep.x, fromY = bestDep.y,
            toCont = bestArr.c, toX = bestArr.x, toY = bestArr.y,
        },
        MakePartyWalkLeg(bestArr.c, bestArr.x, bestArr.y, destX, destY),
    }
end

local function RefineMemberLegs(legs, urgent, onLegUpdated)
    local nav = GLF.Modules and GLF.Modules.NavEngine
    if not (nav and nav.FindCoarse) or (InCombatLockdown and InCombatLockdown()) then return end
    local profile = (UnitFactionGroup and UnitFactionGroup("player")) or nil
    local now = GetTime and GetTime() or 0

    for idx, lg in ipairs(legs) do
        if lg.kind == "party" and not lg.ready and lg.continent ~= nil and lg.fromX and lg.fromY and lg.toX and lg.toY then
            local segKey = lg.segKey or GetLegCacheKey(lg.continent, lg.fromX, lg.fromY, lg.toX, lg.toY)
            local cached = partyLegCache[segKey]
            if cached and cached.points and #cached.points >= 2 and (now - (cached.at or 0)) < 120 then
                lg.points = cached.points
                lg.ready = true
                if onLegUpdated then onLegUpdated(idx, cached.points) end
            elseif partyLegInFlight[segKey] then
                -- Attach callback to already running calculation (zero duplicate jobs!)
                local capturedIdx = idx
                table.insert(partyLegInFlight[segKey], function(cPts)
                    if onLegUpdated then onLegUpdated(capturedIdx, cPts) end
                end)
            else
                local capturedIdx = idx
                partyLegInFlight[segKey] = {
                    function(cPts)
                        if onLegUpdated then onLegUpdated(capturedIdx, cPts) end
                    end,
                }
                activePartyJobs = activePartyJobs + 1
                if WorldMapFrame and WorldMapFrame:IsShown() then
                    SetPartyRush(true)
                end
                local job = nav:FindCoarse(lg.continent, { x = lg.fromX, y = lg.fromY }, { x = lg.toX, y = lg.toY }, function(cPts)
                    activePartyJobs = math.max(0, activePartyJobs - 1)
                    if activePartyJobs == 0 then
                        SetPartyRush(false)
                    end
                    local cbs = partyLegInFlight[segKey]
                    partyLegInFlight[segKey] = nil
                    if cPts and #cPts >= 2 then
                        partyLegCache[segKey] = { points = cPts, at = GetTime and GetTime() or now }
                        if cbs then
                            for _, cb in ipairs(cbs) do
                                cb(cPts)
                            end
                        end
                    end
                end, { profile = profile })
                if urgent and type(job) == "table" then
                    job.urgent = true
                end
            end
        end
    end
end

function RoutePainter:RefreshPartyRoutes(force)
    if GLF and GLF.db and GLF.db.showPartyRoutes == false then
        if #partyRoutes > 0 then
            partyRoutes = {}
            self.needsRedraw = true
        end
        return
    end
    if not (WorldMapFrame and WorldMapFrame:IsShown()) then return end
    if not (IsInGroup and IsInGroup()) or (IsInRaid and IsInRaid()) then
        if #partyRoutes > 0 then
            partyRoutes = {}
            self.needsRedraw = true
        end
        return
    end

    local now = GetTime and GetTime() or 0
    if not force and (now - lastPartyRefresh) < 4.0 then return end
    lastPartyRefresh = now

    -- Determine shared destination: active GPS journey OR active LFG group's dungeon entrance
    local destCont, destX, destY = nil, nil, nil
    local router = GLF.Modules and GLF.Modules.MultimodalRouter
    local j = router and router.GetActiveJourney and router:GetActiveJourney()
    if j and j.destCont ~= nil and j.destX and j.destY then
        destCont, destX, destY = j.destCont, j.destX, j.destY
    else
        local lfg = GLF.Modules and GLF.Modules.LFGManager
        local gdb = GLF.GetGuildDB and GLF:GetGuildDB()
        local activeKey = lfg and lfg._activeListingKey
        local grp = activeKey and gdb and gdb.lfg and gdb.lfg.groups and gdb.lfg.groups[activeKey]
        if grp and grp.dungeonKey and GLF.LocationBridge and GLF.LocationBridge.BuildDungeonEntranceIndex then
            local idx = GLF.LocationBridge:BuildDungeonEntranceIndex()
            local ent = idx and idx[grp.dungeonKey]
            if ent and ent.continent ~= nil and ent.wx and ent.wy then
                destCont, destX, destY = ent.continent, ent.wx, ent.wy
            end
        end
    end

    if destCont == nil or not destX or not destY then
        if #partyRoutes > 0 then
            partyRoutes = {}
            self.needsRedraw = true
        end
        return
    end

    local destKey = string.format("%d:%d:%d", destCont, math.floor(destX + 0.5), math.floor(destY + 0.5))
    local newRoutes = {}
    local classSeen = {}

    for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists and UnitExists(unit) and (not UnitIsConnected or UnitIsConnected(unit)) then
            local mName = UnitName and UnitName(unit)
            local classFile = nil
            if UnitClass then
                local _, cf = UnitClass(unit)
                classFile = cf
            end
            local normCF = (type(classFile) == "string" and classFile ~= "") and string.upper(classFile):gsub("%s+", "") or "UNKNOWN"
            classSeen[normCF] = (classSeen[normCF] or 0) + 1
            local cr, cg, cb = ResolveMemberClassColor(classFile, mName, classSeen[normCF])

            local mx, my, mCont = nil, nil, nil
            if UnitPosition then
                local ok, x, y, _, inst = pcall(UnitPosition, unit)
                if ok and x and y and inst ~= nil then
                    mx, my, mCont = x, y, inst
                end
            end
            if (not mx or not my) and mName and GLF.LocationBridge and GLF.LocationBridge.GetMemberLocation then
                local loc = GLF.LocationBridge:GetMemberLocation(mName)
                if loc and loc.mapID and loc.x and loc.y and C_Map and C_Map.GetWorldPosFromMapPos then
                    local vec = (CreateVector2D and CreateVector2D(loc.x, loc.y)) or { x = loc.x, y = loc.y }
                    local okW, rc, wp = pcall(C_Map.GetWorldPosFromMapPos, loc.mapID, vec)
                    if okW and rc ~= nil and wp then
                        mx = (wp.GetXY and wp:GetXY()) or wp.x
                        my = (wp.GetXY and select(2, wp:GetXY())) or wp.y
                        mCont = rc
                    end
                end
            end

            if mName and mx and my and mCont ~= nil then
                local sameCont = (mCont == destCont)
                local dist = sameCont and sqrt((mx - destX)^2 + (my - destY)^2) or 99999
                if dist > 45 then
                    local cached = partyRouteCache[mName]
                    local needCalc = true
                    if cached and cached.destKey == destKey and cached.mCont == mCont and (now - (cached.at or 0)) < 45 then
                        local moved = sqrt((mx - cached.mx)^2 + (my - cached.my)^2)
                        if moved < 120 then
                            needCalc = false
                        end
                    end

                    local legs = (not needCalc and cached and cached.legs)
                        or BuildMemberRouteLegs(mCont, mx, my, destCont, destX, destY)

                    if legs and #legs > 0 then
                        table.insert(newRoutes, {
                            name = mName,
                            r = cr, g = cg, b = cb,
                            legs = legs,
                        })

                        if needCalc then
                            partyRouteCache[mName] = { mx = mx, my = my, mCont = mCont, destKey = destKey, legs = legs, at = now }
                            local capturedName = mName
                            RefineMemberLegs(legs, false, function(legIdx, cPts)
                                local cRec = partyRouteCache[capturedName]
                                if cRec and cRec.legs and cRec.legs[legIdx] then
                                    cRec.legs[legIdx].points = cPts
                                    cRec.legs[legIdx].ready = true
                                    cRec.at = GetTime and GetTime() or now
                                end
                                for _, pr in ipairs(partyRoutes) do
                                    if pr.name == capturedName and pr.legs and pr.legs[legIdx] then
                                        pr.legs[legIdx].points = cPts
                                        pr.legs[legIdx].ready = true
                                        break
                                    end
                                end
                                RoutePainter.needsRedraw = true
                                if WorldMapFrame and WorldMapFrame:IsShown() then
                                    RoutePainter:RedrawWorldMap()
                                end
                            end)
                        end
                    end
                end
            end
        end
    end

    partyRoutes = newRoutes
    if #partyRoutes > 0 then
        local parent = GetCanvasOverlay()
        if parent then parent:Show() end
    end
    self.needsRedraw = true
end

-- Shows a temporary class-colored route for one specific member (e.g. clicked from LFG card) until WorldMap closes
function RoutePainter:ShowFocusedMemberRoute(memberName, classFile, dungeonKey)
    if not memberName or not dungeonKey then return end
    local lb = GLF.LocationBridge
    if not (lb and lb.GetMemberLocation and lb.BuildDungeonEntranceIndex) then return end

    local idx = lb:BuildDungeonEntranceIndex()
    local ent = idx and idx[dungeonKey]
    if not ent or ent.continent == nil or not ent.wx or not ent.wy then return end

    local loc = lb:GetMemberLocation(memberName)
    if not loc or not loc.mapID or not loc.x or not loc.y then return end

    local mx, my, mCont = nil, nil, nil
    if C_Map and C_Map.GetWorldPosFromMapPos then
        local vec = (CreateVector2D and CreateVector2D(loc.x, loc.y)) or { x = loc.x, y = loc.y }
        local okW, rc, wp = pcall(C_Map.GetWorldPosFromMapPos, loc.mapID, vec)
        if okW and rc ~= nil and wp then
            mx = (wp.GetXY and wp:GetXY()) or wp.x
            my = (wp.GetXY and select(2, wp:GetXY())) or wp.y
            mCont = rc
        end
    end
    if not mx or not my or mCont == nil then return end

    local legs = BuildMemberRouteLegs(mCont, mx, my, ent.continent, ent.wx, ent.wy)
    if not legs or #legs == 0 then return end

    local cr, cg, cb = ResolveMemberClassColor(classFile, memberName)
    focusedMemberRoute = {
        name = memberName,
        r = cr, g = cg, b = cb,
        legs = legs,
    }

    local parent = GetCanvasOverlay()
    if parent then parent:Show() end
    self.needsRedraw = true
    if WorldMapFrame and WorldMapFrame:IsShown() then
        self:RedrawWorldMap()
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.14, function()
            if focusedMemberRoute and focusedMemberRoute.name == memberName and WorldMapFrame and WorldMapFrame:IsShown() then
                local p = GetCanvasOverlay()
                if p then p:Show() end
                RoutePainter.needsRedraw = true
                RoutePainter:RedrawWorldMap()
            end
        end)
    end

    local capturedName = memberName
    RefineMemberLegs(legs, true, function(legIdx, cPts)
        if focusedMemberRoute and focusedMemberRoute.name == capturedName and focusedMemberRoute.legs and focusedMemberRoute.legs[legIdx] then
            focusedMemberRoute.legs[legIdx].points = cPts
            focusedMemberRoute.legs[legIdx].ready = true
            RoutePainter.needsRedraw = true
            if WorldMapFrame and WorldMapFrame:IsShown() then
                RoutePainter:RedrawWorldMap()
            end
        end
    end)
end

function RoutePainter:ClearFocusedMemberRoute()
    if focusedMemberRoute then
        focusedMemberRoute = nil
        self.needsRedraw = true
        local hasOwn = (activeLegs and #activeLegs > 0) or (activePoints and #activePoints >= 2)
        local hasParty = (partyRoutes and #partyRoutes > 0) and not (GLF and GLF.db and GLF.db.showPartyRoutes == false)
        if not hasOwn and not hasParty then
            HideWorldLines(1)
            if overlayFrame then overlayFrame:Hide() end
        elseif WorldMapFrame and WorldMapFrame:IsShown() then
            self:RedrawWorldMap()
        end
    end
end

function RoutePainter:RedrawWorldMap()
    self:RefreshPartyRoutes(false)
    local allowOwnMapLine = not (GLF.db and GLF.db.settings and (GLF.db.settings.navShowWorldMapLine == false or GLF.db.settings.navEnabled == false))
    local hasOwn = allowOwnMapLine and ((activeLegs and #activeLegs > 0) or (activePoints and #activePoints >= 2))
    local hasParty = (partyRoutes and #partyRoutes > 0) and not (GLF and GLF.db and GLF.db.showPartyRoutes == false)
    local hasFocused = (focusedMemberRoute ~= nil and focusedMemberRoute.legs and #focusedMemberRoute.legs > 0)
    if not hasOwn and not hasParty and not hasFocused then
        HideWorldLines(1)
        return
    end

    local parent = GetCanvasOverlay()
    if not parent or not WorldMapFrame or not WorldMapFrame:IsShown() then return end

    local canvas = WorldMapFrame:GetCanvas()
    if not canvas then return end
    local canvasWidth = canvas:GetWidth() or 0
    local canvasHeight = canvas:GetHeight() or 0
    local uiMapID = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    if not uiMapID or canvasWidth <= 0 or canvasHeight <= 0 then
        HideWorldLines(1)
        return
    end

    local openMapAPI = GetActiveOpenMap()

    -- Always ensure overlay sits ABOVE Blizzard map tiles and OpenMap stitched art!
    parent:SetFrameLevel(ComputeOverlayFrameLevel(canvas, openMapAPI))

    -- Projection setup: OpenMap stitched canvas OR fast cached linear map bounds
    local mapBounds = nil
    local lo, hi = -0.05, 1.05
    if openMapAPI then
        lo, hi = -1.0, 2.0
    else
        mapBounds = GetMapBounds(uiMapID)
        if not mapBounds then
            HideWorldLines(1)
            return
        end
    end

    -- True inverse-zoom scaling: keeps route strokes constant in SCREEN PIXELS at every zoom level
    -- (even deep OpenMap street-level zoom > 6x, without canvas-space floors bloating the line!)
    local canvasScale = (WorldMapFrame.GetCanvasScale and WorldMapFrame:GetCanvasScale()) or 1
    if canvasScale <= 0 then canvasScale = 1 end
    canvasScale = math.max(0.5, math.min(32.0, canvasScale))
    local coreThick = math.min(3.4, math.max(0.14, LINE_THICKNESS / canvasScale))
    local outThick = math.min(5.6, math.max(0.24, OUTLINE_THICKNESS / canvasScale))
    local minStepSq = (2.5 / canvasScale) * (2.5 / canvasScale)

    local function ProjectPoint(contID, wx, wy)
        if openMapAPI then
            local ok, u, v = pcall(openMapAPI.CanvasFromWorldPos, contID, wx, wy)
            if ok and type(u) == "number" and type(v) == "number" then
                return u, v
            end
            return nil, nil
        end
        if not mapBounds or mapBounds.c ~= contID then return nil, nil end
        return (wy - mapBounds.left) * mapBounds.invW, (wx - mapBounds.top) * mapBounds.invH
    end

    local legsToDraw = {}
    if hasOwn then
        local ownLegs = activeLegs or {
            { kind = "walk", active = true, continent = activeContinent, points = activePoints }
        }
        for _, lg in ipairs(ownLegs) do
            table.insert(legsToDraw, lg)
        end
    end
    local function AreMemberWalkLegsReady(legs)
        if not legs or #legs == 0 then return false end
        for _, lg in ipairs(legs) do
            if (lg.kind == "party" or not lg.kind) and (not lg.ready or not lg.points or #lg.points < 2) then
                return false
            end
        end
        return true
    end

    local ownLegCount = #legsToDraw
    if hasParty then
        for _, pr in ipairs(partyRoutes) do
            if not (hasFocused and focusedMemberRoute.name == pr.name) and AreMemberWalkLegsReady(pr.legs) then
                for _, lg in ipairs(pr.legs or {}) do
                    table.insert(legsToDraw, {
                        kind = lg.kind or "party",
                        active = false,
                        continent = lg.continent,
                        points = lg.points,
                        fromCont = lg.fromCont, fromX = lg.fromX, fromY = lg.fromY,
                        toCont = lg.toCont, toX = lg.toX, toY = lg.toY,
                        r = pr.r, g = pr.g, b = pr.b,
                    })
                end
            end
        end
    end
    if hasFocused and AreMemberWalkLegsReady(focusedMemberRoute.legs) then
        for _, lg in ipairs(focusedMemberRoute.legs or {}) do
            table.insert(legsToDraw, {
                kind = lg.kind or "party",
                active = false,
                continent = lg.continent,
                points = lg.points,
                fromCont = lg.fromCont, fromX = lg.fromX, fromY = lg.fromY,
                toCont = lg.toCont, toX = lg.toX, toY = lg.toY,
                r = focusedMemberRoute.r, g = focusedMemberRoute.g, b = focusedMemberRoute.b,
                focused = true,
            })
        end
    end

    local lineIdx = 0
    local jointIdx = 0
    local lastEndSX, lastEndSY = nil, nil

    for legNum, leg in ipairs(legsToDraw) do
        -- Cross-continent boat/zeppelin bridge for party members (dashed line, renders across ocean on OpenMap!)
        if leg.kind == "party_transit" then
            if leg.fromCont ~= nil and leg.toCont ~= nil and leg.fromX and leg.fromY and leg.toX and leg.toY then
                local mx1, my1 = ProjectPoint(leg.fromCont, leg.fromX, leg.fromY)
                local mx2, my2 = ProjectPoint(leg.toCont, leg.toX, leg.toY)
                if mx1 and my1 and mx2 and my2 then
                    local cx1, cy1, cx2, cy2 = ClipSegmentToRect(mx1, my1, mx2, my2, lo, hi, lo, hi)
                    if cx1 and lineIdx < MAX_WORLD_SEGMENTS then
                        local sx1, sy1 = cx1 * canvasWidth, -cy1 * canvasHeight
                        local sx2, sy2 = cx2 * canvasWidth, -cy2 * canvasHeight
                        local dx, dy = sx2 - sx1, sy2 - sy1
                        local totalLen = sqrt(dx * dx + dy * dy)
                        if totalLen >= 2 then
                            local alpha = leg.focused and 0.78 or 0.62
                            local lThick = math.max(0.12, coreThick * 0.62)
                            local oThick = math.max(0.20, outThick * 0.58)
                            local dashLen = math.max(0.8, 9.0 / canvasScale)
                            local gapLen = math.max(0.5, 6.0 / canvasScale)
                            local step = dashLen + gapLen
                            local maxDashes = 28
                            local numSteps = math.min(maxDashes, math.max(1, math.ceil(totalLen / step)))
                            step = totalLen / numSteps
                            local drawFrac = math.min(0.65, dashLen / math.max(step, 1e-4))
                            local ux, uy = dx / totalLen, dy / totalLen

                            for d = 0, numSteps - 1 do
                                if lineIdx >= MAX_WORLD_SEGMENTS then break end
                                local dStart = d * step
                                local dEnd = math.min(totalLen, dStart + step * drawFrac)
                                if dEnd - dStart >= 1.2 then
                                    local px1, py1 = sx1 + ux * dStart, sy1 + uy * dStart
                                    local px2, py2 = sx1 + ux * dEnd, sy1 + uy * dEnd
                                    lineIdx = lineIdx + 1
                                    local outline, line = GetLinePair(parent, lineIdx)
                                    outline:SetThickness(oThick)
                                    outline:SetVertexColor(COLOR_SHADOW_R, COLOR_SHADOW_G, COLOR_SHADOW_B, COLOR_SHADOW_A * alpha)
                                    outline:SetStartPoint("TOPLEFT", parent, px1, py1)
                                    outline:SetEndPoint("TOPLEFT", parent, px2, py2)
                                    outline:Show()

                                    line:SetThickness(lThick)
                                    line:SetVertexColor(leg.r or 0.72, leg.g or 0.85, leg.b or 1.0, alpha)
                                    line:SetStartPoint("TOPLEFT", parent, px1, py1)
                                    line:SetEndPoint("TOPLEFT", parent, px2, py2)
                                    line:Show()
                                end
                            end
                        end
                    end
                end
            end
        end

        local pts = leg.points
        local legCont = leg.continent or activeContinent
        if leg.kind ~= "party_transit" and pts and #pts >= 2 and legCont ~= nil then
            local isPartyLeg = (leg.kind == "party")
            local isTransit = (leg.kind == "transit" or leg.kind == "flight")
            local isActiveLeg = leg.active and true or false

            local r, g, b, a
            local lThick, oThick
            if isPartyLeg then
                local alpha = leg.focused and 0.96 or 0.84
                local mult = leg.focused and 0.88 or 0.74
                r, g, b, a = leg.r or 0.72, leg.g or 0.85, leg.b or 1.0, alpha
                lThick = math.max(0.12, coreThick * mult)
                oThick = math.max(0.22, outThick * (leg.focused and 0.85 or 0.72))
            elseif isTransit then
                if leg.kind == "flight" then
                    r, g, b, a = 1.0, 0.85, 0.35, 0.78
                else
                    r, g, b, a = 0.82, 0.90, 1.0, 0.70
                end
                lThick = math.max(0.12, coreThick * 0.58)
                oThick = math.max(0.20, outThick * 0.55)
            elseif isActiveLeg then
                r, g, b, a = COLOR_CORE_R, COLOR_CORE_G, COLOR_CORE_B, COLOR_CORE_A
                lThick = coreThick
                oThick = outThick
            else
                -- Secondary walk leg (after transit/flight)
                r, g, b, a = 0.05, 0.85, 0.98, 0.65
                lThick = math.max(0.14, coreThick * 0.82)
                oThick = math.max(0.24, outThick * 0.80)
            end
            local jointSize = math.max(0.18, lThick * 0.72)

            local nPts = #pts
            local startIdx = (not isPartyLeg and legNum == 1) and activeStartIdx or 1
            if startIdx < 1 then startIdx = 1 end
            if startIdx > nPts then startIdx = nPts end

            local prevMX, prevMY = nil, nil
            local lastDrawnSX, lastDrawnSY = nil, nil
            if not isPartyLeg and legNum == 1 and activeProjX and activeProjY then
                local pmx, pmy = ProjectPoint(legCont, activeProjX, activeProjY)
                if pmx and pmy then
                    prevMX, prevMY = pmx, pmy
                end
            end

            for i = startIdx, nPts do
                local pt = pts[i]
                local wx = pt.x or pt[1]
                local wy = pt.y or pt[2]
                local mx, my = ProjectPoint(legCont, wx, wy)

                if mx and my then
                    if prevMX then
                        local cx1, cy1, cx2, cy2 = ClipSegmentToRect(prevMX, prevMY, mx, my, lo, hi, lo, hi)
                        if cx1 and lineIdx < MAX_WORLD_SEGMENTS then
                            local sx1, sy1 = cx1 * canvasWidth, -cy1 * canvasHeight
                            local sx2, sy2 = cx2 * canvasWidth, -cy2 * canvasHeight
                            local startX = lastDrawnSX or sx1
                            local startY = lastDrawnSY or sy1
                            local dx = sx2 - startX
                            local dy = sy2 - startY
                            local isLast = (i == nPts)
                            if (dx * dx + dy * dy >= minStepSq or isLast or isTransit) then
                                lineIdx = lineIdx + 1
                                local outline, line = GetLinePair(parent, lineIdx)
                                outline:SetThickness(oThick)
                                outline:SetVertexColor(COLOR_SHADOW_R, COLOR_SHADOW_G, COLOR_SHADOW_B, COLOR_SHADOW_A * a)
                                outline:SetStartPoint("TOPLEFT", parent, startX, startY)
                                outline:SetEndPoint("TOPLEFT", parent, sx2, sy2)
                                outline:Show()

                                line:SetThickness(lThick)
                                line:SetVertexColor(r, g, b, a)
                                line:SetStartPoint("TOPLEFT", parent, startX, startY)
                                line:SetEndPoint("TOPLEFT", parent, sx2, sy2)
                                line:Show()

                                if not isLast and not isTransit and mx >= lo and mx <= hi and my >= lo and my <= hi then
                                    jointIdx = jointIdx + 1
                                    local jd = GetJointDot(parent, jointIdx)
                                    jd:SetSize(jointSize, jointSize)
                                    jd:SetVertexColor(r, g, b, a)
                                    jd:SetPoint("CENTER", parent, "TOPLEFT", sx2, sy2)
                                    jd:Show()
                                end

                                -- Keep continuity if endpoint is inside view; reset if clipped at border
                                if mx >= lo and mx <= hi and my >= lo and my <= hi then
                                    lastDrawnSX, lastDrawnSY = sx2, sy2
                                else
                                    lastDrawnSX, lastDrawnSY = nil, nil
                                end
                            end
                        else
                            lastDrawnSX, lastDrawnSY = nil, nil
                        end
                    end

                    prevMX, prevMY = mx, my
                    if not isPartyLeg and legNum == ownLegCount and i == nPts and mx >= lo and mx <= hi and my >= lo and my <= hi then
                        lastEndSX = mx * canvasWidth
                        lastEndSY = -my * canvasHeight
                    end
                else
                    prevMX, prevMY = nil, nil
                    lastDrawnSX, lastDrawnSY = nil, nil
                end
            end
        end
    end

    -- Glowing destination target ring at the final leg's endpoint
    if lastEndSX and lastEndSY then
        if not destRing then
            destRing = parent:CreateTexture(nil, "OVERLAY")
            destRing:SetTexture(MEDIA .. "ring")
            destRing:SetVertexColor(0.20, 1.0, 0.55, 0.95)
        end
        local ringSize = math.min(20, math.max(1.2, 18 / canvasScale))
        destRing:SetSize(ringSize, ringSize)
        destRing:SetPoint("CENTER", parent, "TOPLEFT", lastEndSX, lastEndSY)
        destRing:Show()
    elseif destRing then
        destRing:Hide()
    end

    HideWorldLines(lineIdx + 1, jointIdx + 1)
end

local function GetMinimapLinePair(parent, idx)
    local outline = mmOutlinePool[idx]
    if not outline then
        outline = parent:CreateLine(nil, "OVERLAY", nil, -1)
        outline:SetTexture(MEDIA .. "line-soft")
        outline:SetVertexColor(COLOR_SHADOW_R, COLOR_SHADOW_G, COLOR_SHADOW_B, 0.85)
        outline:SetThickness(4.8)
        mmOutlinePool[idx] = outline
    end
    local line = mmLinePool[idx]
    if not line then
        line = parent:CreateLine(nil, "OVERLAY", nil, 1)
        line:SetTexture(MEDIA .. "line-soft")
        line:SetVertexColor(COLOR_CORE_R, COLOR_CORE_G, COLOR_CORE_B, 0.95)
        line:SetThickness(2.4)
        mmLinePool[idx] = line
    end
    return outline, line
end

local function HideMinimapLines(fromIdx)
    if fromIdx <= lastMMLineCount then
        for i = fromIdx, lastMMLineCount do
            if mmLinePool[i] then mmLinePool[i]:Hide() end
            if mmOutlinePool[i] then mmOutlinePool[i]:Hide() end
        end
    end
    lastMMLineCount = fromIdx - 1
    HideMinimapDots(1)
end

-- Exact circle-clipping for segment (ax, ay) -> (bx, by) inside radius^2 = r2 (Polestar math)
local function ClipSegmentToCircle(ax, ay, bx, by, r2)
    local dx, dy = bx - ax, by - ay
    local a = dx * dx + dy * dy
    if a < 1e-4 then return nil end
    local b = ax * dx + ay * dy
    local c = ax * ax + ay * ay - r2
    local disc = b * b - a * c
    if disc <= 0 then return nil end
    local s = sqrt(disc)
    local t0 = (-b - s) / a
    local t1 = (-b + s) / a
    if t0 < 0 then t0 = 0 end
    if t1 > 1 then t1 = 1 end
    if t0 >= t1 then return nil end
    return ax + dx * t0, ay + dy * t0, ax + dx * t1, ay + dy * t1
end

function RoutePainter:RedrawMinimap(playerX, playerY, isRotating, facing)
    if GLF.db and GLF.db.settings and (GLF.db.settings.navShowMinimapLine == false or GLF.db.settings.navEnabled == false) then
        HideMinimapLines(1)
        return
    end
    if not activePoints or #activePoints < 2 or not activeContinent then
        HideMinimapLines(1)
        return
    end

    local parent = GetMinimapOverlay()
    if not parent or not Minimap or not Minimap:IsShown() then return end

    if not playerX or not playerY then
        if UnitPosition then
            local ok, x, y, _, inst = pcall(UnitPosition, "player")
            if ok and x and y and inst == activeContinent then
                playerX, playerY = x, y
            end
        end
    end
    if not playerX or not playerY then
        HideMinimapLines(1)
        return
    end

    if isRotating == nil then
        isRotating = GetCVar and GetCVar("rotateMinimap") == "1"
        facing = (isRotating and GetPlayerFacing and GetPlayerFacing()) or 0
    end

    local mmRadius = (Minimap:GetWidth() or 140) * 0.5
    local viewRadiusYards = GetMinimapViewRadius()
    if viewRadiusYards <= 0 then return end
    local scale = mmRadius / viewRadiusYards
    local clipR = mmRadius - 4
    local clipR2 = clipR * clipR
    local cosF, sinF = 1, 0
    if isRotating and facing then
        cosF, sinF = cos(facing), sin(facing)
    end

    local function WorldToMM(wx, wy)
        local sx = (playerY - wy) * scale
        local sy = (wx - playerX) * scale
        if isRotating and facing then
            return sx * cosF + sy * sinF, -sx * sinF + sy * cosF
        end
        return sx, sy
    end

    local lineIdx = 0
    local nPts = #activePoints
    local startIdx = activeStartIdx
    if startIdx < 1 then startIdx = 1 end
    if startIdx > nPts then startIdx = nPts end

    local ax, ay = WorldToMM(
        activeProjX or (activePoints[startIdx].x or activePoints[startIdx][1]),
        activeProjY or (activePoints[startIdx].y or activePoints[startIdx][2])
    )

    -- Draw live lead-in correction segment from player center (0, 0) to the nearest point on the path (ax, ay)
    -- so the minimap route never detaches from the player arrow when stepping off-path!
    if (ax * ax + ay * ay) >= 4.0 then
        local cx1, cy1, cx2, cy2 = ClipSegmentToCircle(0, 0, ax, ay, clipR2)
        if cx1 and lineIdx < MAX_MINIMAP_LINES then
            lineIdx = lineIdx + 1
            local outline, line = GetMinimapLinePair(parent, lineIdx)
            outline:SetStartPoint("CENTER", Minimap, cx1, cy1)
            outline:SetEndPoint("CENTER", Minimap, cx2, cy2)
            outline:Show()

            line:SetStartPoint("CENTER", Minimap, cx1, cy1)
            line:SetEndPoint("CENTER", Minimap, cx2, cy2)
            line:Show()
        end
    end

    for i = startIdx, nPts do
        local pt = activePoints[i]
        local bx, by = WorldToMM(pt.x or pt[1], pt.y or pt[2])

        local x1, y1, x2, y2 = ClipSegmentToCircle(ax, ay, bx, by, clipR2)
        if x1 and lineIdx < MAX_MINIMAP_LINES then
            local dx, dy = x2 - x1, y2 - y1
            if dx * dx + dy * dy >= 2.0 then
                lineIdx = lineIdx + 1
                local outline, line = GetMinimapLinePair(parent, lineIdx)
                outline:SetStartPoint("CENTER", Minimap, x1, y1)
                outline:SetEndPoint("CENTER", Minimap, x2, y2)
                outline:Show()

                line:SetStartPoint("CENTER", Minimap, x1, y1)
                line:SetEndPoint("CENTER", Minimap, x2, y2)
                line:Show()
            end
        end

        ax, ay = bx, by
        if lineIdx >= MAX_MINIMAP_LINES then break end
    end

    HideMinimapLines(lineIdx + 1)
end

-- Ensure WorldMapFrame OnShow/OnHide hooks are registered even before the first own GPS route
local mapInitFrame = CreateFrame("Frame")
mapInitFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
mapInitFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_ENTERING_WORLD")
    if WorldMapFrame then
        GetCanvasOverlay()
    end
end)

-- ============================================================================
-- Deeprun Tram (Instance 369) Minimap Track 1 / Track 2 Labels
-- Track 1 (North, closer to exit): x = 4.6 | Track 2 (South): x = -45.4
-- ============================================================================
local tramMMFrame = nil
local tramMMBadges = nil

local function CreateTramMinimapBadge(parent, numText)
    local b = CreateFrame("Frame", nil, parent)
    b:SetSize(18, 18)
    b:EnableMouse(false)

    local bg = b:CreateTexture(nil, "ARTWORK")
    bg:SetAllPoints()
    bg:SetTexture(MEDIA .. "ring")
    bg:SetVertexColor(0.10, 0.78, 0.96, 0.95)
    b.bg = bg

    local fill = b:CreateTexture(nil, "BACKGROUND")
    fill:SetPoint("TOPLEFT", 2, -2)
    fill:SetPoint("BOTTOMRIGHT", -2, 2)
    fill:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    fill:SetVertexColor(0.05, 0.08, 0.14, 0.90)
    b.fill = fill

    local txt = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if GLF.UI and GLF.UI.Theme and GLF.UI.Theme.ApplyFont then
        GLF.UI.Theme:ApplyFont(txt, 10, "OUTLINE")
    end
    txt:SetPoint("CENTER", b, "CENTER", 0, 0)
    txt:SetText(numText)
    b.txt = txt
    b:Hide()
    return b
end

local function CreateTramTrackLine(parent)
    local out = parent:CreateLine(nil, "ARTWORK", nil, -1)
    out:SetTexture(MEDIA .. "line-soft")
    out:SetThickness(5.2)
    out:SetVertexColor(COLOR_SHADOW_R, COLOR_SHADOW_G, COLOR_SHADOW_B, 0.85)
    out:Hide()

    local line = parent:CreateLine(nil, "ARTWORK", nil, 0)
    line:SetTexture(MEDIA .. "line-soft")
    line:SetThickness(2.6)
    line:Hide()
    return out, line
end

local function EnsureTramMinimapOverlay()
    if tramMMFrame or not Minimap then return end
    tramMMFrame = CreateFrame("Frame", nil, Minimap)
    tramMMFrame:SetAllPoints(Minimap)
    tramMMFrame:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    tramMMFrame:EnableMouse(false)
    tramMMFrame:Hide()

    local out1, line1 = CreateTramTrackLine(tramMMFrame)
    local out2, line2 = CreateTramTrackLine(tramMMFrame)

    tramMMBadges = {
        t1 = CreateTramMinimapBadge(tramMMFrame, "1"),
        t2 = CreateTramMinimapBadge(tramMMFrame, "2"),
        out1 = out1, line1 = line1,
        out2 = out2, line2 = line2,
    }

    local elapsedAcc = 0
    tramMMFrame:SetScript("OnUpdate", function(self, elapsed)
        elapsedAcc = elapsedAcc + elapsed
        if elapsedAcc < 0.08 then return end
        elapsedAcc = 0

        local vf = rawget(_G, "VoyagerForever")
        local yieldToVoyager = (type(vf) == "table") and (not vf.db or not vf.db.settings or vf.db.settings.showTramMinimapTracks ~= false)
        if yieldToVoyager or (GLF.db and GLF.db.settings and GLF.db.settings.tramMinimapTracks == false) then
            tramMMBadges.t1:Hide()
            tramMMBadges.t2:Hide()
            tramMMBadges.out1:Hide(); tramMMBadges.line1:Hide()
            tramMMBadges.out2:Hide(); tramMMBadges.line2:Hide()
            return
        end
        if not UnitPosition then self:Hide(); return end
        local ok, px, py, _, inst = pcall(UnitPosition, "player")
        if not ok or inst ~= 369 or not px or not py then
            tramMMBadges.t1:Hide()
            tramMMBadges.t2:Hide()
            tramMMBadges.out1:Hide(); tramMMBadges.line1:Hide()
            tramMMBadges.out2:Hide(); tramMMBadges.line2:Hide()
            self:Hide()
            return
        end

        local isSW = (py >= 1250)
        local platY = isSW and 2500.0 or 22.0
        local railY1 = isSW and 2435.0 or -15.0
        local railY2 = isSW and 2530.0 or 78.0
        local mmRadius = (Minimap:GetWidth() or 140) * 0.5
        local viewRadius = GetMinimapViewRadius()
        if viewRadius <= 0 then return end
        local scale = mmRadius / viewRadius
        local clipR = mmRadius - 4
        local clipR2 = clipR * clipR
        local maxR2 = (mmRadius - 10) * (mmRadius - 10)

        local isRotating = GetCVar and GetCVar("rotateMinimap") == "1"
        local facing = (isRotating and GetPlayerFacing and GetPlayerFacing()) or 0
        local cosF, sinF = isRotating and cos(facing) or 1, isRotating and sin(facing) or 0

        local function ToMM(wx, wy)
            local sx = (py - wy) * scale
            local sy = (wx - px) * scale
            if isRotating then
                return sx * cosF + sy * sinF, -sx * sinF + sy * cosF
            end
            return sx, sy
        end

        -- Highlight whichever track is arriving next in bright green, the other in red
        local nextRouteId = nil
        local tm = GLF.Modules and GLF.Modules.TransitManager
        if tm and tm.GetNextArrival then
            local _, _, isTimed, bestRouteId = tm:GetNextArrival("tram", "tram-stormwind-ironforge", isSW and "a" or "b")
            if isTimed then nextRouteId = bestRouteId end
        end

        local tracks = {
            { badge = tramMMBadges.t1, out = tramMMBadges.out1, line = tramMMBadges.line1, wx = 4.6,   id = "tram-176080" },
            { badge = tramMMBadges.t2, out = tramMMBadges.out2, line = tramMMBadges.line2, wx = -45.4, id = "tram-176082" },
        }
        for _, t in ipairs(tracks) do
            local r, g, b
            if nextRouteId == nil then
                r, g, b = 0.35, 0.78, 0.96
            elseif nextRouteId == t.id then
                r, g, b = 0.22, 0.96, 0.50 -- Bright emerald green: arriving next / boarding
            else
                r, g, b = 0.96, 0.26, 0.26 -- Vivid red: other track
            end

            -- Draw rail line clipped to Minimap circle
            local ax, ay = ToMM(t.wx, railY1)
            local bx, by = ToMM(t.wx, railY2)
            local x1, y1, x2, y2 = ClipSegmentToCircle(ax, ay, bx, by, clipR2)
            if x1 then
                t.out:SetStartPoint("CENTER", Minimap, x1, y1)
                t.out:SetEndPoint("CENTER", Minimap, x2, y2)
                t.out:Show()
                t.line:SetVertexColor(r, g, b, 0.92)
                t.line:SetStartPoint("CENTER", Minimap, x1, y1)
                t.line:SetEndPoint("CENTER", Minimap, x2, y2)
                t.line:Show()
            else
                t.out:Hide()
                t.line:Hide()
            end

            -- Draw circular Track 1 / Track 2 badge on the rail
            local sx, sy = ToMM(t.wx, platY)
            if (sx * sx + sy * sy) <= maxR2 then
                t.badge:ClearAllPoints()
                t.badge:SetPoint("CENTER", Minimap, "CENTER", sx, sy)
                t.badge.bg:SetVertexColor(r, g, b, 1.0)
                t.badge.txt:SetTextColor(r, g, b)
                t.badge:Show()
            else
                t.badge:Hide()
            end
        end
    end)
end

local tramZoneWatcher = CreateFrame("Frame")
tramZoneWatcher:RegisterEvent("PLAYER_ENTERING_WORLD")
tramZoneWatcher:RegisterEvent("ZONE_CHANGED_NEW_AREA")
tramZoneWatcher:SetScript("OnEvent", function()
    C_Timer.After(0.5, function()
        if not UnitPosition then return end
        local ok, _, _, _, inst = pcall(UnitPosition, "player")
        if ok and inst == 369 then
            EnsureTramMinimapOverlay()
            if tramMMFrame then tramMMFrame:Show() end
        elseif tramMMFrame then
            tramMMFrame:Hide()
        end
    end)
end)
