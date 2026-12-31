-- ============================================================================
-- Guild Ledger: Forever - Modules/Travel/OpenMapBridge.lua
-- Optional OpenMapAPI v5 Integration (Zero hard dependency — safe no-op if OpenMap is absent)
-- 1. OpenMap Show Menu toggles ("Guild Ledger" section, star-able onto OpenMap tray)
-- 2. Live "Guild Ledger" section on OpenMap Dungeon/Raid map cards (LFG, Scheduled Runs, Lockouts)
-- 3. Smooth OpenMap camera glide helper (ShowWorld + WorldFromMap)
-- 4. Event-driven redraws on OpenMap_StitchedChanged & OpenMap_ViewChanged
-- ============================================================================

local _, GLF = ...

local OpenMapBridge = {}
GLF.Modules = GLF.Modules or {}
GLF.Modules.OpenMapBridge = OpenMapBridge

local initialized = false
local OWNER = "GuildLedgerForever"

local function GetOpenMapAPI()
    local api = rawget(_G, "OpenMapAPI")
    if type(api) == "table" and tonumber(api.major) == 1 then
        return api
    end
    return nil
end

local function NormalizeName(str)
    if type(str) ~= "string" then return "" end
    local s = string.lower(str)
    s = string.gsub(s, "^the%s+", "")
    s = string.gsub(s, "[^%a%d]", "")
    return s
end

local function NamesMatch(a, b)
    local na, nb = NormalizeName(a), NormalizeName(b)
    if na == "" or nb == "" then return false end
    return na == nb or string.find(na, nb, 1, true) ~= nil or string.find(nb, na, 1, true) ~= nil
end

-- ============================================================================
-- 1. Smooth OpenMap Glide Helper (used by LocationSyncBridge:ShowOnMap)
-- ============================================================================
function OpenMapBridge:GlideToMapPoint(uiMapID, x, y, zoom)
    local api = GetOpenMapAPI()
    if not (api and api.IsStitched and api.IsStitched() and api.WorldFromMap and api.ShowWorld) then
        return false
    end
    if type(uiMapID) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then
        return false
    end
    if x > 1 or y > 1 then
        x = x / 100
        y = y / 100
    end
    local ok, u, v = pcall(api.WorldFromMap, uiMapID, x, y)
    if ok and u and v then
        local targetZoom = zoom or 5.5
        local okShow = pcall(api.ShowWorld, u, v, targetZoom)
        return okShow == true
    end
    return false
end

-- ============================================================================
-- 2. OpenMap Dungeon/Raid Card Section (Active Guild LFG + Scheduled Runs + Lockouts)
-- ============================================================================
local function BuildDungeonCardSection(info)
    if type(info) ~= "table" or type(info.instances) ~= "table" or #info.instances == 0 then
        return nil
    end

    local gdb = GLF.GetGuildDB and GLF:GetGuildDB()
    local lines = {}
    local now = (GetServerTime and GetServerTime()) or time()
    local L = GLF.L or {}

    -- Collect instance names & raid flag from OpenMap's card info
    local instNames = {}
    local isRaidCard = false
    for _, inst in ipairs(info.instances) do
        if inst and inst.name and inst.name ~= "" then
            table.insert(instNames, inst.name)
        end
        if inst and inst.raid then
            isRaidCard = true
        end
    end
    if #instNames == 0 then return nil end

    local function MatchesAnyInstance(candidate)
        if not candidate or candidate == "" then return false end
        for _, iname in ipairs(instNames) do
            if NamesMatch(candidate, iname) then return true end
        end
        return false
    end

    -- A. Active Guild LFG Groups
    if gdb and gdb.lfg and type(gdb.lfg.groups) == "table" then
        for leader, grp in pairs(gdb.lfg.groups) do
            if type(grp) == "table" and MatchesAnyInstance(grp.dungeon or grp.dungeonName or grp.instance) then
                local maxP = tonumber(grp.maxPlayers) or (isRaidCard and 40 or 5)
                local curP = tonumber(grp.currentPlayers) or 1
                if type(grp.members) == "table" then
                    local cnt = 0
                    for _ in pairs(grp.members) do cnt = cnt + 1 end
                    if cnt > curP then curP = cnt end
                end
                local note = (grp.note and grp.note ~= "") and (" — " .. string.sub(grp.note, 1, 36)) or ""
                table.insert(lines, string.format("|cff38D975LFG:|r %s (%d/%d)%s",
                    tostring(leader), curP, maxP, note))
            end
        end
    end

    -- B. Upcoming Scheduled Guild Runs
    local runsStore = GLF.db and GLF.db.factionrealm and GLF.db.factionrealm.scheduledRuns
    if type(runsStore) == "table" then
        local matchedRuns = {}
        for _, run in pairs(runsStore) do
            if type(run) == "table" and not run.deleted and (tonumber(run.scheduledAt) or 0) >= (now - 1800) then
                if MatchesAnyInstance(run.dungeon or run.activityName or run.title) then
                    table.insert(matchedRuns, run)
                end
            end
        end
        table.sort(matchedRuns, function(a, b)
            return (tonumber(a.scheduledAt) or 0) < (tonumber(b.scheduledAt) or 0)
        end)
        for i = 1, math.min(3, #matchedRuns) do
            local r = matchedRuns[i]
            local signCount = 0
            if type(r.signups) == "table" then
                for _, s in pairs(r.signups) do
                    if type(s) == "table" and s.status ~= "DECLINED" then
                        signCount = signCount + 1
                    end
                end
            end
            local timeStr = date and r.scheduledAt and date("%m/%d %H:%M", r.scheduledAt) or ""
            table.insert(lines, string.format("|cff66CCFFRun:|r %s |cffFFD700%s|r (%d signed)",
                tostring(r.title or r.dungeon or "Guild Run"), timeStr, signCount))
        end
    end

    -- C. Raid Lockouts Summary (for Raids)
    if isRaidCard and gdb and gdb.raids and type(gdb.raids.memberLockouts) == "table" then
        local lockedCount = 0
        for _, mData in pairs(gdb.raids.memberLockouts) do
            if type(mData) == "table" and type(mData.instances) == "table" then
                for rKey, instLock in pairs(mData.instances) do
                    if type(instLock) == "table" and (tonumber(instLock.resetAt) or 0) > now then
                        if MatchesAnyInstance(instLock.name or rKey) then
                            lockedCount = lockedCount + 1
                            break
                        end
                    end
                end
            end
        end
        if lockedCount > 0 then
            table.insert(lines, string.format("|cffE5B842Raid Lockouts:|r %d guild member(s) saved", lockedCount))
        end
    end

    if #lines == 0 then
        return nil
    end

    return (L["OPENMAP_SECTION_TITLE"] or "Guild Ledger"), lines
end

-- ============================================================================
-- 3. OpenMap Show Menu Toggles ("Guild Ledger" section)
-- ============================================================================
local function RegisterOpenMapMenuToggles(api)
    if not api.RegisterMenuToggle then return end
    local L = GLF.L or {}
    local sec = "Guild Ledger"

    local function RefreshPins()
        if GLF.LocationBridge and GLF.LocationBridge.UpdateNativeMapOverlay then
            GLF.LocationBridge:UpdateNativeMapOverlay()
        end
    end

    local function RefreshRoutes()
        if GLF.UI and GLF.UI.RoutePainter then
            GLF.UI.RoutePainter.needsRedraw = true
            if WorldMapFrame and WorldMapFrame:IsShown() then
                GLF.UI.RoutePainter:RedrawWorldMap()
            end
        end
    end

    pcall(api.RegisterMenuToggle, OWNER, {
        id = "guild_members",
        label = L["OPENMAP_TOGGLE_GUILD_PINS"] or "Guild Members",
        icon = "Interface\\Icons\\INV_Misc_Coin_02",
        tab = "show",
        section = sec,
        get = function() return GLF.db and GLF.db.settings and GLF.db.settings.showMapPins ~= false end,
        set = function(v)
            if GLF.db and GLF.db.settings then GLF.db.settings.showMapPins = v and true or false end
            RefreshPins()
        end,
    })

    pcall(api.RegisterMenuToggle, OWNER, {
        id = "party_routes",
        label = L["OPENMAP_TOGGLE_PARTY_ROUTES"] or "Party Routes",
        icon = "Interface\\Icons\\Ability_Hunter_Pathfinding",
        tab = "show",
        section = sec,
        get = function() return not (GLF.db and GLF.db.showPartyRoutes == false) end,
        set = function(v)
            local on = v and true or false
            if GLF.db then GLF.db.showPartyRoutes = on end
            if GLF.UI and GLF.UI.WorldMapTransitButton and GLF.UI.WorldMapTransitButton.UpdatePartyRouteButtonVisual then
                GLF.UI.WorldMapTransitButton:UpdatePartyRouteButtonVisual()
            end
            if GLF.UI and GLF.UI.RoutePainter then
                if not on and GLF.UI.RoutePainter.ClearFocusedMemberRoute then
                    GLF.UI.RoutePainter:ClearFocusedMemberRoute()
                end
                if GLF.UI.RoutePainter.RefreshPartyRoutes then
                    GLF.UI.RoutePainter:RefreshPartyRoutes(true)
                end
            end
            RefreshRoutes()
        end,
        onRightClick = function()
            if GLF.UI and GLF.UI.RoutePainter and GLF.UI.RoutePainter.RefreshPartyRoutes then
                GLF.UI.RoutePainter:RefreshPartyRoutes(true)
            end
        end,
        rightClickTip = L["OPENMAP_TIP_REFRESH_PARTY"] or "Refresh party routes",
    })

    pcall(api.RegisterMenuToggle, OWNER, {
        id = "timetable",
        label = L["OPENMAP_TOGGLE_TIMETABLE"] or "City Timetable",
        icon = "Interface\\Icons\\INV_Misc_PocketWatch_01",
        tab = "show",
        section = sec,
        get = function()
            local card = GLF.UI and GLF.UI.TransitTimetableCard
            return card and card.IsShown and card:IsShown() or false
        end,
        set = function(v)
            local card = GLF.UI and GLF.UI.TransitTimetableCard
            if card then
                if v and card.Show then card:Show()
                elseif not v and card.Hide then card:Hide()
                elseif card.Toggle then card:Toggle() end
            end
        end,
        grey = false,
    })

    pcall(api.RegisterMenuToggle, OWNER, {
        id = "flights_known",
        label = L["OPENMAP_TOGGLE_FM_KNOWN"] or "Flight Masters (Known)",
        icon = "Interface\\Icons\\Ability_Mount_Gryphon_01",
        tab = "show",
        section = sec,
        get = function() return GLF.db and GLF.db.settings and GLF.db.settings.showMapFlightNodesKnown ~= false end,
        set = function(v)
            local on = v and true or false
            if GLF.db and GLF.db.settings then
                GLF.db.settings.showMapFlightNodesKnown = on
                GLF.db.settings.showMapFlightNodes = on or (GLF.db.settings.showMapFlightNodesUnknown ~= false)
            end
            RefreshPins()
        end,
    })

    pcall(api.RegisterMenuToggle, OWNER, {
        id = "flights_unknown",
        label = L["OPENMAP_TOGGLE_FM_UNKNOWN"] or "Flight Masters (Undiscovered)",
        icon = "Interface\\Icons\\INV_Misc_Map_01",
        tab = "show",
        section = sec,
        get = function() return GLF.db and GLF.db.settings and GLF.db.settings.showMapFlightNodesUnknown ~= false end,
        set = function(v)
            local on = v and true or false
            if GLF.db and GLF.db.settings then
                GLF.db.settings.showMapFlightNodesUnknown = on
                GLF.db.settings.showMapFlightNodes = on or (GLF.db.settings.showMapFlightNodesKnown ~= false)
            end
            RefreshPins()
        end,
    })
end

function OpenMapBridge:RefreshMenuToggles()
    local api = GetOpenMapAPI()
    if api and api.RefreshMenuToggles then
        pcall(api.RefreshMenuToggles)
    end
end

-- ============================================================================
-- 4. OpenMap Boat & Zeppelin Tooltip Live Timetable Hook (Zero Taint + 1s Live Ticker)
-- ============================================================================
local tooltipHooked = false
local isInjectingTooltip = false
local tooltipTicker = nil
local activeTooltipState = nil -- { tr = ..., side = ..., lineIdx = ... }
local zoneNameCache = {}

-- Maps city/harbor uiMapIDs to the outdoor zone names OpenMap displays in "To <Zone>" tooltips
local ZONE_ALIASES = {
    [1453] = { "elwynn forest", "stormwind", "stormwind city", "stormwind harbor" },
    [1411] = { "durotar", "orgrimmar" },
    [1420] = { "tirisfal glades", "undercity", "brill" },
    [1438] = { "teldrassil", "rut'theran", "darnassus" },
    [1437] = { "wetlands", "menethil", "menethil harbor" },
    [1445] = { "dustwallow marsh", "theramore" },
    [1439] = { "darkshore", "auberdine" },
    [1434] = { "stranglethorn", "stranglethorn vale", "booty bay", "grom'gol" },
    [1413] = { "barrens", "the barrens", "ratchet" },
    [1424] = { "hillsbrad", "hillsbrad foothills", "southshore" },
    [1446] = { "tanaris", "steamwheedle" },
    [1444] = { "feralas", "feathermoon", "forgotten coast" },
    [1416] = { "alterac", "dalaran", "hillsbrad" },
    [1412] = { "mulgore", "thunder bluff" },
}

local function GetMapNameCached(uiMapID)
    if not uiMapID then return "" end
    if zoneNameCache[uiMapID] ~= nil then return zoneNameCache[uiMapID] end
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(uiMapID)
    local n = (info and info.name) or ""
    zoneNameCache[uiMapID] = n
    return n
end

local function FormatTTTime(sec)
    if GLF and GLF.FormatTime then return GLF:FormatTime(sec) end
    sec = math.max(0, math.floor((sec or 0) + 0.5))
    return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

local function BuildCountdownLine(tr, side)
    local tm = GLF.Modules and GLF.Modules.TransitManager
    local L = GLF.L or {}
    local rideSec = (side == "b") and (tr.ba or tr.ab or 90) or (tr.ab or 90)
    local waitDef = (side == "b") and (tr.waitB or tr.waitA or 150) or (tr.waitA or 150)

    if tm and tm.GetNextArrival then
        local arrSec, depSec, isTimed = tm:GetNextArrival(tr.kind, tr.id, side)
        if isTimed and arrSec ~= nil then
            if arrSec <= 0 then
                return "|cff38D975" .. string.format(L["TRAVEL_BOARDING_FMT"] or "Boarding! Departs in: %s", FormatTTTime(depSec or 15)) .. "|r"
            else
                return "|cffFFCC00" .. string.format(L["TRAVEL_ARRIVES_DEP_FMT"] or "Arrives: %s (Departs: %s)", FormatTTTime(arrSec), FormatTTTime(depSec or (arrSec + 60))) .. "|r"
            end
        end
    end
    return string.format("|cff8892A0%s: %s  |  ~%s|r",
        L["TRAVEL_SEARCHING_SCHEDULE"] or "Timetable",
        FormatTTTime(rideSec), FormatTTTime(waitDef))
end

local function StopTooltipTicker()
    if tooltipTicker then
        tooltipTicker:Cancel()
        tooltipTicker = nil
    end
    activeTooltipState = nil
end

local function MatchTransportForTooltip(kindHint, line2, cursorMapID)
    local transports = GLF.Data and GLF.Data.Transports
    if not transports or not line2 or line2 == "" then return nil, nil end
    local low2 = string.lower(line2)

    local function SideMatchesText(side, txt)
        if not side then return false end
        local dockLow = string.lower(side[1] or "")
        local zLow = string.lower(GetMapNameCached(side[5]))
        if dockLow ~= "" and string.find(txt, dockLow, 1, true) then return true end
        if zLow ~= "" and string.find(txt, zLow, 1, true) then return true end
        local aliases = side[5] and ZONE_ALIASES[side[5]]
        if aliases then
            for _, al in ipairs(aliases) do
                if string.find(txt, al, 1, true) then return true end
            end
        end
        return false
    end

    local cursorZoneLow = cursorMapID and string.lower(GetMapNameCached(cursorMapID)) or ""
    local function SideMatchesCursor(side)
        if not side or not cursorMapID then return false end
        if side[5] == cursorMapID then return true end
        if cursorZoneLow ~= "" and SideMatchesText(side, cursorZoneLow) then return true end
        return false
    end

    -- 1. Prefer exact cursor zone (including city/outdoor aliases like Stormwind <-> Elwynn Forest) + destination match
    for _, tr in ipairs(transports) do
        if (not kindHint or tr.kind == kindHint) and tr.a and tr.b then
            if SideMatchesCursor(tr.a) and SideMatchesText(tr.b, low2) then
                return tr, "a"
            end
            if SideMatchesCursor(tr.b) and SideMatchesText(tr.a, low2) then
                return tr, "b"
            end
        end
    end

    -- 2. Fallback: route line hover ("Wetlands - Dustwallow Marsh") where both sides appear in line2
    for _, tr in ipairs(transports) do
        if (not kindHint or tr.kind == kindHint) and tr.a and tr.b then
            if SideMatchesText(tr.a, low2) and SideMatchesText(tr.b, low2) then
                return tr, "a"
            end
        end
    end

    -- 3. Fallback: single destination match
    for _, tr in ipairs(transports) do
        if (not kindHint or tr.kind == kindHint) and tr.a and tr.b then
            if SideMatchesText(tr.b, low2) then return tr, "a" end
            if SideMatchesText(tr.a, low2) then return tr, "b" end
        end
    end
    return nil, nil
end

local issecretvalueFn  = rawget(_G, "issecretvalue")
local canaccessvalueFn = rawget(_G, "canaccessvalue")
local function IsSecret(v)
    if v == nil then return false end
    if type(issecretvalueFn) == "function" then
        local ok, res = pcall(issecretvalueFn, v)
        if ok and res then return true end
    end
    if type(canaccessvalueFn) == "function" then
        local ok, res = pcall(canaccessvalueFn, v)
        if ok and res == false then return true end
    end
    return false
end

local function HookOpenMapTransitTooltip(api)
    if tooltipHooked or not GameTooltip or not GameTooltip.HookScript then return end
    tooltipHooked = true

    GameTooltip:HookScript("OnHide", function()
        StopTooltipTicker()
    end)

    GameTooltip:HookScript("OnShow", function(tt)
        if isInjectingTooltip then return end
        StopTooltipTicker()
        if not (WorldMapFrame and WorldMapFrame:IsShown()) then return end
        local line1FS = _G["GameTooltipTextLeft1"]
        local line2FS = _G["GameTooltipTextLeft2"]
        local line1 = line1FS and line1FS:GetText()
        local line2 = line2FS and line2FS:GetText()
        if IsSecret(line1) or IsSecret(line2) or type(line1) ~= "string" or type(line2) ~= "string" then return end

        local low1 = string.lower(line1)
        local kindHint = nil
        if low1 == "boat" or low1 == "hajó" or low1 == "schiff" or low1 == "boot" then
            kindHint = "boat"
        elseif low1 == "zeppelin" then
            kindHint = "zeppelin"
        elseif low1 == "airship" or low1 == "léghajó" or low1 == "luftschiff" then
            kindHint = "airship"
        else
            return
        end

        -- Avoid duplicate injection if already added
        local numLines = tt:NumLines() or 0
        for i = 1, numLines do
            local fs = _G["GameTooltipTextLeft" .. i]
            local txt = fs and fs:GetText()
            if (not IsSecret(txt)) and type(txt) == "string" and string.find(txt, "Guild Ledger", 1, true) then
                return
            end
        end

        local cursorMapID = nil
        if api and api.CursorPosition and api.MapAt then
            local ok, u, v = pcall(api.CursorPosition)
            if ok and u and v then
                local okM, mid = pcall(api.MapAt, u, v)
                if okM and mid then cursorMapID = mid end
            end
        end

        local tr, side = MatchTransportForTooltip(kindHint, line2, cursorMapID)
        if not tr then return end

        local fromName = (side == "b") and tr.b[1] or tr.a[1]
        local toName   = (side == "b") and tr.a[1] or tr.b[1]

        isInjectingTooltip = true
        tt:AddLine(" ")
        tt:AddLine(string.format("|cffE5B842Guild Ledger|r — |cffffffff%s -> %s|r", fromName, toName))
        tt:AddLine(BuildCountdownLine(tr, side))
        local countdownIdx = tt:NumLines()
        tt:Show()
        isInjectingTooltip = false

        -- Live 1-second ticking countdown while cursor hovers over the dock/route
        activeTooltipState = { tr = tr, side = side, lineIdx = countdownIdx }
        tooltipTicker = C_Timer.NewTicker(1.0, function()
            if not activeTooltipState or not GameTooltip or not GameTooltip:IsShown() then
                StopTooltipTicker()
                return
            end
            local fs = _G["GameTooltipTextLeft" .. activeTooltipState.lineIdx]
            if fs and fs.SetText then
                fs:SetText(BuildCountdownLine(activeTooltipState.tr, activeTooltipState.side))
            else
                StopTooltipTicker()
            end
        end)
    end)
end

-- ============================================================================
-- 5. Event-Driven Redraw Callbacks & Initialization
-- ============================================================================
function OpenMapBridge:Init()
    if initialized then return end
    local api = GetOpenMapAPI()
    if not api then return end
    initialized = true

    RegisterOpenMapMenuToggles(api)
    HookOpenMapTransitTooltip(api)

    if api.RegisterDungeonSection then
        pcall(api.RegisterDungeonSection, OWNER, BuildDungeonCardSection)
    end

    if api.RegisterCallback then
        pcall(api.RegisterCallback, OpenMapBridge, "OpenMap_StitchedChanged", function()
            if GLF.UI and GLF.UI.RoutePainter then
                GLF.UI.RoutePainter.needsRedraw = true
                if WorldMapFrame and WorldMapFrame:IsShown() then
                    GLF.UI.RoutePainter:RedrawWorldMap()
                end
            end
            if GLF.LocationBridge and GLF.LocationBridge.UpdateNativeMapOverlay then
                GLF.LocationBridge:UpdateNativeMapOverlay()
            end
        end)

        pcall(api.RegisterCallback, OpenMapBridge, "OpenMap_ViewChanged", function()
            if GLF.UI and GLF.UI.RoutePainter and WorldMapFrame and WorldMapFrame:IsShown() then
                GLF.UI.RoutePainter.needsRedraw = true
                GLF.UI.RoutePainter:RedrawWorldMap()
            end
        end)
    end

    GLF:Debug("OpenMapBridge: Registered OpenMapAPI v" .. tostring(api.version or 1) .. " integrations.")
end

-- Auto-init shortly after PLAYER_LOGIN so OpenMap has finished loading regardless of load order
GLF:RegisterGameEvent("PLAYER_LOGIN", function()
    C_Timer.After(1.5, function()
        OpenMapBridge:Init()
    end)
end)
