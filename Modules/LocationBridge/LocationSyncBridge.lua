-- ============================================================================
-- Guild Ledger: Forever - Modules/LocationBridge/LocationSyncBridge.lua
-- Zero-Flood OpenMap Location Bridge & Symbiosis Architecture
-- Interface: 16001 (WoW: Forever Modern Client Engine)
-- ============================================================================

local _, GLF = ...
local Theme = GLF.UI and GLF.UI.Theme
local L = GLF.L

local LocationSyncBridge = {}
GLF:RegisterModule("LocationSyncBridge", LocationSyncBridge)
GLF.LocationBridge = LocationSyncBridge

local PREFIX = "OpenMapLoc"
local TICK_INTERVAL = 2.0         -- Check position every 2 seconds
local SEND_EVERY_MOVE = 10.0      -- Broadcast interval (seconds) while moving
local SEND_EVERY_STILL = 60.0     -- Broadcast interval (seconds) while stationary
local MOVE_THRESHOLD = 0.002      -- Minimum map delta to count as moving
local GONE_AFTER = 150.0          -- 2.5 minutes without word -> stale location

LocationSyncBridge.memberLocations = {}   -- canonicalName -> { mapID, x, y, class, level, zoneName, precise, updatedAt }
LocationSyncBridge.memberTravelStates = {} -- canonicalName -> { onTaxi, taxiDest, totalSec, startTime, updatedAt }
LocationSyncBridge.lastSent = { mapID = 0, x = 0, y = 0, at = 0 }
LocationSyncBridge.isSharing = false
LocationSyncBridge.isOpenMapPresent = false

local zoneNameCache = {}

local function FormatTime(sec)
    if GLF and GLF.FormatTime then
        return GLF:FormatTime(sec)
    end
    sec = math.max(0, math.floor(tonumber(sec) or 0))
    local m = math.floor(sec / 60)
    local s = sec % 60
    return string.format("%d:%02d", m, s)
end

local function CheckOpenMapLoaded()
    local isLoaded = false
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        isLoaded = C_AddOns.IsAddOnLoaded("OpenMap") or false
    elseif IsAddOnLoaded then
        isLoaded = IsAddOnLoaded("OpenMap") or false
    end
    LocationSyncBridge.isOpenMapPresent = isLoaded
    return isLoaded
end

local function GetZoneName(mapID)
    if not mapID or type(mapID) ~= "number" then return "Unknown" end
    if zoneNameCache[mapID] then return zoneNameCache[mapID] end
    if C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, mapID)
        if ok and info and info.name and info.name ~= "" then
            zoneNameCache[mapID] = info.name
            return info.name
        end
    end
    return "Map " .. tostring(mapID)
end

local function GetPlayerCurrentMapPos()
    if IsInInstance and IsInInstance() then return nil end
    if not C_Map or not C_Map.GetBestMapForUnit or not C_Map.GetPlayerMapPosition then return nil end

    local mapID = C_Map.GetBestMapForUnit("player")
    if not mapID or type(mapID) ~= "number" or mapID <= 0 then return nil end

    local pos = C_Map.GetPlayerMapPosition(mapID, "player")
    if not pos then return nil end

    local x, y
    if pos.GetXY then
        x, y = pos:GetXY()
    elseif pos.x and pos.y then
        x, y = pos.x, pos.y
    end

    if not x or not y or type(x) ~= "number" or type(y) ~= "number" then return nil end
    if x <= 0 and y <= 0 then return nil end
    if x > 1 or y > 1 then return nil end

    return mapID, x, y
end

-- ============================================================================
-- Outbound Throttled Transmitter (Zero-Flood Symbiosis)
-- ============================================================================
function LocationSyncBridge:OnTick()
    -- 1. Must be in a guild to share with guildmates
    if not IsInGuild or not IsInGuild() then
        if self.isSharing then self:StopSharing() end
        return
    end

    -- 2. User setting check
    if GLF.db and GLF.db.settings and GLF.db.settings.locationSharing == false then
        if self.isSharing then self:StopSharing() end
        return
    end

    -- 3. Zero-Flood Symbiosis:
    -- If OpenMap is already loaded on this client, OpenMap's own transmitter
    -- handles broadcasting the location. Guild Ledger stays in 100% silent listener
    -- mode to prevent duplicate packets or network overhead!
    if CheckOpenMapLoaded() then
        if self.isSharing then
            self.isSharing = false
        end
        return
    end

    -- 4. In instance -> silent, stop sharing
    if IsInInstance and IsInInstance() then
        if self.isSharing then self:StopSharing() end
        return
    end

    -- 5. Extract current player map coordinates
    local mapID, x, y = GetPlayerCurrentMapPos()
    if not mapID then
        if self.isSharing then self:StopSharing() end
        return
    end

    local now = GetTime()
    local moved = (mapID ~= self.lastSent.mapID)
        or (math.abs(x - (self.lastSent.x or 0)) > MOVE_THRESHOLD)
        or (math.abs(y - (self.lastSent.y or 0)) > MOVE_THRESHOLD)

    local interval = moved and SEND_EVERY_MOVE or SEND_EVERY_STILL
    if (now - (self.lastSent.at or 0)) < interval then
        return
    end

    -- 6. Construct OpenMap-compatible payload: "L1\t<mapID>\t<x>\t<y>\t<class>\t<level>"
    local _, class = UnitClass("player")
    local level = UnitLevel("player") or 1
    local payload = string.format("L1\t%d\t%.4f\t%.4f\t%s\t%d", mapID, x, y, class or "WARRIOR", level)

    GLF.Compat.SendAddonMessage(PREFIX, payload, "GUILD")

    self.lastSent.mapID = mapID
    self.lastSent.x = x
    self.lastSent.y = y
    self.lastSent.at = now
    self.isSharing = true
end

function LocationSyncBridge:StopSharing()
    if self.isSharing then
        self.isSharing = false
        self.lastSent.at = 0
        pcall(GLF.Compat.SendAddonMessage, PREFIX, "L0", "GUILD")
    end
end

-- ============================================================================
-- Inbound Listener: Receives "OpenMapLoc" broadcasts from OpenMap & GLF peers
-- ============================================================================
function LocationSyncBridge:OnAddonMessage(prefix, text, channel, sender)
    if prefix ~= PREFIX then return end
    if not text or text == "" then return end

    local cleanSender = GLF:ShortName(sender)
    local myName = GLF:GetPlayerShortName()
    if GLF:IsSamePlayer(cleanSender, myName) then return end

    local kind, mStr, xStr, yStr, classStr, lvlStr = strsplit("\t", text, 6)

    if kind == "L1" then
        local mapID = tonumber(mStr)
        local x = tonumber(xStr)
        local y = tonumber(yStr)
        local level = tonumber(lvlStr) or 1

        if mapID and x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
            local zName = GetZoneName(mapID)
            local canonical = GLF.CanonicalMemberName and GLF:CanonicalMemberName(cleanSender) or cleanSender

            local entry = {
                sender = cleanSender,
                mapID = mapID,
                x = x,
                y = y,
                class = classStr or "WARRIOR",
                level = level,
                zoneName = zName,
                precise = true,
                updatedAt = GetTime(),
            }

            self.memberLocations[canonical] = entry
            self.memberLocations[cleanSender] = entry

            GLF:Emit("GLF_MEMBER_LOCATION_UPDATED", cleanSender, entry)
        end
    elseif kind == "L0" then
        local canonical = GLF.CanonicalMemberName and GLF:CanonicalMemberName(cleanSender) or cleanSender
        self.memberLocations[canonical] = nil
        self.memberLocations[cleanSender] = nil
        GLF:Emit("GLF_MEMBER_LOCATION_UPDATED", cleanSender, nil)
    end
end

-- ============================================================================
-- Public Query & Format API
-- ============================================================================
function LocationSyncBridge:GetMemberLocation(name)
    if not name or name == "" then return nil end
    local clean = GLF:ShortName(name)
    local canonical = GLF.CanonicalMemberName and GLF:CanonicalMemberName(clean) or clean
    local now = GetTime()

    -- 1. If checking local player, query live position directly
    if GLF:IsSamePlayer(clean, GLF:GetPlayerShortName()) then
        local mapID, x, y = GetPlayerCurrentMapPos()
        if mapID then
            local _, class = UnitClass("player")
            return {
                sender = clean,
                mapID = mapID,
                x = x,
                y = y,
                class = class or "WARRIOR",
                level = UnitLevel("player") or 1,
                zoneName = GetZoneName(mapID),
                precise = true,
                updatedAt = now,
            }
        else
            return {
                sender = clean,
                zoneName = GetRealZoneText() or "Unknown",
                precise = false,
                updatedAt = now,
            }
        end
    end

    -- 2. Check precise live coordinates cache
    local entry = self.memberLocations[canonical] or self.memberLocations[clean]
    if entry then
        if (now - (entry.updatedAt or 0)) <= GONE_AFTER then
            return entry
        else
            self.memberLocations[canonical] = nil
            self.memberLocations[clean] = nil
        end
    end

    -- 3. Fallback to Guild Roster area
    local rInfo = GLF:FindGuildMemberInfo(clean)
    if rInfo and rInfo.online and rInfo.zone and rInfo.zone ~= "" then
        return {
            sender = clean,
            zoneName = rInfo.zone,
            class = rInfo.class or "WARRIOR",
            level = rInfo.level or 1,
            precise = false,
            updatedAt = now,
        }
    end

    return nil
end

function LocationSyncBridge:FormatMemberLocation(name)
    local loc = self:GetMemberLocation(name)
    if not loc or not loc.zoneName or loc.zoneName == "" then
        return nil
    end

    if loc.precise and loc.x and loc.y then
        return string.format("%s (%.1f, %.1f)", loc.zoneName, loc.x * 100, loc.y * 100)
    else
        return loc.zoneName
    end
end

function LocationSyncBridge:GetOnlineMemberCountByZone()
    local zoneCounts = {}
    local rosterMap = GLF:GetAllGuildRosterMap()
    local seen = {}
    for _, m in pairs(rosterMap) do
        local sName = m.name and GLF:ShortName(m.name)
        if m.online and sName and not seen[sName] then
            seen[sName] = true
            local loc = self:GetMemberLocation(sName)
            local z = (loc and loc.zoneName) or m.zone or "Unknown"
            zoneCounts[z] = (zoneCounts[z] or 0) + 1
        end
    end
    return zoneCounts
end

function LocationSyncBridge:GetMembersInZone(targetZone)
    if not targetZone or targetZone == "" then return {} end
    local results = {}
    local targetLow = string.lower(strtrim(targetZone))
    local rosterMap = GLF:GetAllGuildRosterMap()
    local seen = {}
    for _, m in pairs(rosterMap) do
        local sName = m.name and GLF:ShortName(m.name)
        if m.online and sName and not seen[sName] then
            seen[sName] = true
            local loc = self:GetMemberLocation(sName)
            local z = (loc and loc.zoneName) or m.zone or ""
            if string.lower(z) == targetLow then
                table.insert(results, {
                    name = sName,
                    class = m.class,
                    level = m.level,
                    location = loc,
                })
            end
        end
    end
    return results
end

function LocationSyncBridge:IsOpenMapActive()
    return CheckOpenMapLoaded()
end

function LocationSyncBridge:IsBroadcasting()
    return self.isSharing
end

-- ============================================================================
-- P2P Transit & Travel State Sync (Zero-Flood via SyncEngine)
-- ============================================================================
function LocationSyncBridge:OnSyncTravelState(body, sender)
    if not body or not sender then return end
    local cleanSender = GLF:ShortName(sender)
    local myName = GLF:GetPlayerShortName()
    if GLF:IsSamePlayer(cleanSender, myName) then return end
    local canonical = GLF.CanonicalMemberName and GLF:CanonicalMemberName(cleanSender) or cleanSender

    if body == "LAND" then
        if self.memberTravelStates then
            self.memberTravelStates[canonical] = nil
            self.memberTravelStates[cleanSender] = nil
        end
        GLF:Emit("GLF_MEMBER_TRAVEL_STATE_UPDATED", cleanSender, nil)
    else
        local prefix, dest, durStr, startStr = strsplit(":", body, 4)
        if prefix == "TAXI" and dest and durStr and startStr then
            local dur = tonumber(durStr) or 120
            local startTime = tonumber(startStr) or GetServerTime()
            local entry = {
                onTaxi = true,
                taxiDest = dest,
                totalSec = dur,
                startTime = startTime,
                updatedAt = GetTime(),
            }
            self.memberTravelStates = self.memberTravelStates or {}
            self.memberTravelStates[canonical] = entry
            self.memberTravelStates[cleanSender] = entry
            GLF:Emit("GLF_MEMBER_TRAVEL_STATE_UPDATED", cleanSender, entry)
        end
    end
end

-- ============================================================================
-- Dungeon Entrance Geometry & Travel State Resolver
-- ============================================================================
local DUNGEON_KEY_TO_INSTANCE_NAME = {
    RFC = "Ragefire Chasm",
    HOT = "The Hall of Thanes",
    ROL = "Ruins of Lordaeron",
    DM = "Deadmines",
    WC = "Wailing Caverns",
    SFK = "Shadowfang Keep",
    BFD = "Blackfathom Deeps",
    EXS = "Excavation Site",
    STOCK = "Stormwind Stockade",
    COD = "City of Dalaran",
    GNOM = "Gnomeregan",
    RFK = "Razorfen Kraul",
    SM_GY = "Scarlet Monastery - Graveyard",
    SM_LIB = "Scarlet Monastery - Library",
    TDC = "The Drowned City",
    SM_ARM = "Scarlet Monastery - Armory",
    SM_CAT = "Scarlet Monastery - Cathedral",
    RFD = "Razorfen Downs",
    KDS = "Krol'dok Stronghold",
    ULD = "Uldaman",
    ZF = "Zul'Farrak",
    MAUR = "Maraudon",
    AIP = "Alcaz Prison",
    ST = "Sunken Temple",
    BRD = "Blackrock Depths",
    BMH = "Blackmaw Hold",
    LBRS = "Lower Blackrock Spire",
    DM_E = "Dire Maul - East",
    DM_W = "Dire Maul - West",
    DM_N = "Dire Maul - North",
    STRAT = "Stratholme",
    SCHOLO = "Scholomance",
    SHT = "Shaper's Terrace",
    UBRS = "Upper Blackrock Spire",
}

local dungeonEntranceIndex = nil

function LocationSyncBridge:BuildDungeonEntranceIndex()
    if dungeonEntranceIndex then return dungeonEntranceIndex end
    dungeonEntranceIndex = {}
    local pData = GLF.WorldMapPOIData and GLF.WorldMapPOIData.instances
    if not pData then return dungeonEntranceIndex end

    for _, entry in ipairs(pData) do
        local c = entry[1]
        local wx = entry[2]
        local wy = entry[3]
        local mapID = entry.map
        local instances = entry[4] or {}

        local resolvedCont = c
        local resolvedWx = (not mapID) and wx or nil
        local resolvedWy = (not mapID) and wy or nil
        if resolvedCont == nil and mapID and wx and wy and C_Map and C_Map.GetWorldPosFromMapPos then
            local posVec = (CreateVector2D and CreateVector2D(wx, wy)) or { x = wx, y = wy }
            local okW, rCont, wPos = pcall(C_Map.GetWorldPosFromMapPos, mapID, posVec)
            if okW and rCont ~= nil and wPos then
                local rwx = (wPos.GetXY and wPos:GetXY()) or wPos.x
                local rwy = (wPos.GetXY and select(2, wPos:GetXY())) or wPos.y
                if rwx and rwy then
                    resolvedCont = rCont
                    resolvedWx = rwx
                    resolvedWy = rwy
                end
            end
        end

        for _, inst in ipairs(instances) do
            local instName = inst[2] or ""
            local lowerName = string.lower(instName)
            for dKey, targetName in pairs(DUNGEON_KEY_TO_INSTANCE_NAME) do
                if string.find(lowerName, string.lower(targetName), 1, true) or string.find(string.lower(targetName), lowerName, 1, true) then
                    dungeonEntranceIndex[dKey] = {
                        continent = resolvedCont,
                        wx = resolvedWx,
                        wy = resolvedWy,
                        mapID = mapID,
                        mapX = mapID and wx or nil,
                        mapY = mapID and wy or nil,
                        name = instName,
                    }
                end
            end
        end
    end
    return dungeonEntranceIndex
end

function LocationSyncBridge:GetDungeonEntranceDistance(loc, dungeonKey)
    if not dungeonKey or not loc then return nil, false end
    local dMeta = GLF:GetDungeonInfo(dungeonKey)
    local idx = self:BuildDungeonEntranceIndex()
    local ent = idx and idx[dungeonKey]

    -- Check if in same instance zone
    if loc.zoneName and dMeta and dMeta.zone then
        if string.lower(loc.zoneName) == string.lower(dMeta.name) then
            return 0, true
        end
    end

    if not ent then
        if loc.zoneName and dMeta and dMeta.zone then
            if string.lower(loc.zoneName) == string.lower(dMeta.zone) then
                return nil, false
            end
        end
        return nil, false
    end

    -- Coordinate calculation
    if loc.precise and loc.mapID and loc.x and loc.y then
        -- Custom dungeon with direct zone map coordinates
        if ent.mapID and ent.mapID == loc.mapID and ent.mapX and ent.mapY then
            local dx = (ent.mapX - loc.x) * 2000.0
            local dy = (ent.mapY - loc.y) * 2000.0
            local dist = math.sqrt((dx * dx) + (dy * dy))
            return dist, (dist <= 120)
        end

        -- World coordinates via C_Map
        if ent.continent and ent.wx and ent.wy and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
            local ok, cID, wPos = pcall(C_Map.GetWorldPosFromMapPos, loc.mapID, CreateVector2D(loc.x, loc.y))
            if ok and cID == ent.continent and wPos then
                local px, py = nil, nil
                if wPos.GetXY then px, py = wPos:GetXY() elseif wPos.x and wPos.y then px, py = wPos.x, wPos.y end
                if px and py then
                    local dx = ent.wx - px
                    local dy = ent.wy - py
                    local dist = math.sqrt((dx * dx) + (dy * dy))
                    return dist, (dist <= 120)
                end
            end
        end
    end

    -- Fallback: Check if in dungeon zone
    if loc.zoneName and dMeta and dMeta.zone then
        if string.lower(loc.zoneName) == string.lower(dMeta.zone) then
            return nil, false
        end
    end

    return nil, false
end

function LocationSyncBridge:GetMemberTravelState(name, dungeonKey)
    if not name or name == "" then return nil end
    local clean = GLF:ShortName(name)
    local canonical = GLF.CanonicalMemberName and GLF:CanonicalMemberName(clean) or clean
    local isMe = GLF:IsSamePlayer(clean, GLF:GetPlayerShortName())
    local now = GetTime()
    local serverNow = GetServerTime()

    local dMeta = dungeonKey and GLF:GetDungeonInfo(dungeonKey)
    local dName = (dMeta and dMeta.name) or dungeonKey or "Dungeon"

    -- 1. Check if on Taxi (flight master)
    local taxiDest = nil
    local taxiRemaining = nil
    if isMe then
        local FT = GLF.Modules.FlightTracker
        local flight = FT and FT.GetActiveFlight and FT:GetActiveFlight()
        if flight and flight.isAirborne then
            taxiDest = flight.toName
            local elapsed = now - (flight.startTime or now)
            taxiRemaining = math.max(1, math.floor(flight.totalDuration - elapsed))
        end
    else
        local tState = self.memberTravelStates and (self.memberTravelStates[canonical] or self.memberTravelStates[clean])
        if tState and tState.onTaxi then
            local elapsed = serverNow - (tState.startTime or serverNow)
            local rem = (tState.totalSec or 120) - elapsed
            if rem > 0 then
                taxiDest = tState.taxiDest
                taxiRemaining = math.floor(rem)
            else
                if self.memberTravelStates then
                    self.memberTravelStates[canonical] = nil
                    self.memberTravelStates[clean] = nil
                end
            end
        end
    end

    if taxiDest and taxiRemaining and taxiRemaining > 0 then
        local timeStr = FormatTime(taxiRemaining)
        return {
            state = "ON_TAXI",
            badgeText = string.format("|cff66CCFF[Repül -> %s: %s]|r", taxiDest, timeStr),
            destName = taxiDest,
            remainingSec = taxiRemaining,
            tooltipTitle = "|cff66CCFFRepülés Taxival|r",
            tooltipLines = {
                string.format("Célállomás: |cffFFFFFF%s|r", taxiDest),
                string.format("Becsült érkezés: |cffFFD700%s|r", timeStr),
                "A repülési időt a FlightTracker és a klán mérései alapján számítjuk.",
            },
        }
    end

    -- 2. Location & Coordinates Query
    local loc = self:GetMemberLocation(clean)
    local zoneText = (loc and loc.zoneName) or (isMe and GetRealZoneText and GetRealZoneText()) or "Unknown"

    -- 2a. Check if inside instance
    local inInst = false
    local currentZone = (isMe and GetRealZoneText and GetRealZoneText()) or (loc and loc.zoneName) or ""
    local isTramZone = (string.find(currentZone, "Deeprun") ~= nil)

    if not isTramZone then
        if isMe then
            local inside, instType = false, nil
            if IsInInstance then inside, instType = IsInInstance() end
            if inside and (instType == "party" or instType == "raid") then
                if dName and (string.find(string.lower(dName), string.lower(currentZone), 1, true) or string.find(string.lower(currentZone), string.lower(dName), 1, true)) then
                    inInst = true
                end
            end
        else
            if loc and loc.zoneName and dName then
                if string.find(string.lower(dName), string.lower(loc.zoneName), 1, true)
                    or string.find(string.lower(loc.zoneName), string.lower(dName), 1, true) then
                    inInst = true
                end
            end
        end
    end

    if inInst then
        return {
            state = "AT_DUNGEON",
            badgeText = "|cff38D975[OK Instánál]|r",
            zoneName = zoneText,
            tooltipTitle = "|cff38D975Az Instánál Tartózkodik|r",
            tooltipLines = {
                "A játékos jelenleg az instán belül vagy közvetlenül a kapunál van.",
                "Készen áll az indulásra!",
            },
        }
    end

    -- 3. Check if near Dock / Tram / Ferry
    local TM = GLF.Modules.TransitManager
    local TB = GLF.Modules.TravelBridge
    local dock, dockDist = nil, nil

    if isMe and TM and TM.GetDockNearPlayer then
        dock, dockDist = TM:GetDockNearPlayer(40)
    elseif loc and loc.precise and loc.mapID and loc.x and loc.y and TM and TM.GetDockNearCoords then
        dock, dockDist = TM:GetDockNearCoords(loc.mapID, loc.x, loc.y, 40)
    end

    if dock then
        local caption = TB and TB:GetTransitCaption(dock.kind, dock.serviceId, dock.side)
        local arrIn, depIn, isTimed = TB and TB:GetNextArrival(dock.kind, dock.serviceId, dock.side)
        local timeInfo = ""
        if isTimed then
            if arrIn == 0 then
                timeInfo = string.format("Dokkolt, indul: %s", FormatTime(depIn or 30))
            else
                timeInfo = string.format("Érkezik: %s", FormatTime(arrIn or 60))
            end
        else
            timeInfo = caption or "Várakozik"
        end

        local kindName = (dock.kind == "tram") and "Metró" or ((dock.kind == "zeppelin") and "Zeppelin" or "Hajó")
        local stationShort = dock.stationName or "Kikötő"
        return {
            state = "AT_DOCK",
            badgeText = string.format("|cffFFD700[%s: %s]|r", kindName, timeInfo),
            dock = dock,
            tooltipTitle = string.format("|cffFFD700Kikötőben / Állomáson: %s|r", stationShort),
            tooltipLines = {
                string.format("Jármű: |cffFFFFFF%s (%s)|r", kindName, dock.destinationName and ("-> " .. dock.destinationName) or ""),
                string.format("Menetrend: |cff38D975%s|r", caption or timeInfo),
                "A menetrendet a CMaNGOS / Polestar determinisztikus órája és a klán észlelései adják.",
            },
        }
    end

    -- 4. Check distance & real multimodal ETA to Dungeon Entrance / Meeting stone
    if dungeonKey and self.GetDungeonEntranceDistance and loc then
        local distYards, isAtEntrance = self:GetDungeonEntranceDistance(loc, dungeonKey)
        if isAtEntrance then
            return {
                state = "AT_DUNGEON",
                badgeText = "|cff38D975[OK Kapunál]|r",
                distanceYards = distYards or 0,
                zoneName = zoneText,
                tooltipTitle = "|cff38D975A Találkozási Kőnél / Kapunál|r",
                tooltipLines = {
                    string.format("Távolság a kaputól: |cff38D975~%d yard|r", math.floor(distYards or 0)),
                    "Azonnal idézhet vagy beléphet az instába!",
                },
            }
        else
            -- For local player, prefer MultimodalRouter's real route ETA (includes Flight / Tram / Boat!)
            local realEtaSec = nil
            local routeSummary = nil
            if isMe and GLF.Modules and GLF.Modules.MultimodalRouter and GLF.Modules.MultimodalRouter.FindBestRoute then
                local idx = self:BuildDungeonEntranceIndex()
                local ent = idx and idx[dungeonKey]
                if ent and ent.continent ~= nil and ent.wx and ent.wy then
                    local best = GLF.Modules.MultimodalRouter:FindBestRoute(ent.continent, ent.wx, ent.wy, ent.name or dName)
                    if best and best.totalSec and best.totalSec > 0 then
                        realEtaSec = math.floor(best.totalSec + 0.5)
                        routeSummary = best.summary
                    end
                end
            end

            if realEtaSec or (distYards and distYards > 0) then
                local etaSec = realEtaSec or math.floor((distYards * 1.45) / 7.0)
                local etaStr = FormatTime(etaSec)
                local shortZone = (zoneText and zoneText ~= "Unknown" and zoneText ~= "") and zoneText or ""
                local badge = (shortZone ~= "")
                    and string.format("|cff66CCFF~%s|r |cffA0AEC0(%s)|r", etaStr, shortZone)
                    or string.format("|cff66CCFF~%s|r", etaStr)
                local lines = {
                    string.format("Jelenlegi helyszín: |cffFFFFFF%s|r", shortZone ~= "" and shortZone or "Ismeretlen"),
                    string.format("Becsült érkezési idő: |cff66CCFF~%s|r", etaStr),
                }
                if distYards and distYards > 0 then
                    table.insert(lines, string.format("Légvonalbeli távolság: |cffFFD700~%d yard|r", math.floor(distYards)))
                end
                if routeSummary and routeSummary ~= "" then
                    table.insert(lines, string.format("Ajánlott útvonal: |cff38D975%s|r", routeSummary))
                end
                return {
                    state = "TRAVELING",
                    badgeText = badge,
                    distanceYards = distYards,
                    etaSeconds = etaSec,
                    zoneName = zoneText,
                    tooltipTitle = string.format("|cff66CCFFUtazás -> %s|r", dName),
                    tooltipLines = lines,
                }
            end
        end
    end

    -- 5. Fallback: Zone presence only
    if zoneText and zoneText ~= "Unknown" and zoneText ~= "" then
        return {
            state = "TRAVELING",
            badgeText = string.format("|cffA0AEC0[%s]|r", zoneText),
            zoneName = zoneText,
            tooltipTitle = "|cffA0AEC0Helyszín információ|r",
            tooltipLines = {
                string.format("Zóna: |cffFFFFFF%s|r", zoneText),
                (loc and loc.precise and string.format("Koordináták: (%.1f, %.1f)", loc.x * 100, loc.y * 100)) or "Klánlista alapján észlelve.",
            },
        }
    end

    return {
        state = "UNKNOWN",
        badgeText = "",
        tooltipTitle = "Nincs utazási adat",
        tooltipLines = { "A játékos helyzete még nem ismert." },
    }
end

-- ============================================================================
-- Interactive World Map Focus & Navigation Helper
-- ============================================================================
function LocationSyncBridge:ShowOnMap(mapID, x, y)
    if not mapID or type(mapID) ~= "number" or mapID <= 0 then return end

    -- 1. Ensure the WorldMapFrame is open and displaying the correct zone (combat-safe)
    local function EnsureWorldMapOpen()
        if InCombatLockdown and InCombatLockdown() then return end
        if WorldMapFrame then
            if not WorldMapFrame:IsShown() then
                if ToggleWorldMap then
                    pcall(ToggleWorldMap)
                elseif ShowUIPanel then
                    pcall(ShowUIPanel, WorldMapFrame)
                else
                    WorldMapFrame:Show()
                end
            end
            if WorldMapFrame.SetMapID then
                pcall(WorldMapFrame.SetMapID, WorldMapFrame, mapID)
            end
        elseif OpenWorldMap then
            pcall(OpenWorldMap, mapID)
        end
    end

    EnsureWorldMapOpen()

    -- 2. OpenMap integration: Glide and focus with high-detail player zoom (22.0)
    -- OpenMap Zoom Reference:
    --   1.0 = Full Azeroth (all continents)
    --   2.5 = Continent view (Eastern Kingdoms / Kalimdor)
    --   12-16 = Zone view (e.g. Dun Morogh / Riverglades)
    --   20-24 = Player focus / local area detailed zoom
    local targetZoom = 22.0

    local function ApplyOpenMapFocus()
        EnsureWorldMapOpen()
        if OpenMapAPI and OpenMapAPI.WorldFromMap and OpenMapAPI.ShowWorld then
            if x and y then
                local u, v = OpenMapAPI.WorldFromMap(mapID, x, y)
                if u and v then
                    OpenMapAPI.ShowWorld(u, v, targetZoom)
                end
            end
        end
    end

    ApplyOpenMapFocus()
    -- Repeat shortly after opening to ensure OpenMap's opening transition settles at the target zoom
    if C_Timer and C_Timer.After then
        C_Timer.After(0.08, ApplyOpenMapFocus)
    end
end

-- ============================================================================
-- Native WorldMap Canvas Pins & Zone Presence Card (Active when OpenMap is absent)
-- ============================================================================
LocationSyncBridge.pinPool = {}
LocationSyncBridge.zoneBadge = nil
LocationSyncBridge.zoneCard = nil
LocationSyncBridge._nativeMapHooked = false

local function GetClassColor(class)
    if type(class) == "string" then
        if C_ClassColor and C_ClassColor.GetClassColor then
            local cc = C_ClassColor.GetClassColor(class)
            if cc then return cc.r, cc.g, cc.b end
        end
        if RAID_CLASS_COLORS and RAID_CLASS_COLORS[class] then
            local cc = RAID_CLASS_COLORS[class]
            return cc.r, cc.g, cc.b
        end
    end
    return 1, 1, 1
end

function LocationSyncBridge:GetOrCreatePin(index, canvas)
    local pin = self.pinPool[index]
    if not pin then
        pin = CreateFrame("Button", nil, nil)
        pin:SetParent(canvas)
        pin:SetSize(16, 16)
        pin:SetFrameLevel(canvas:GetFrameLevel() + 35)
        pin._glfFrame = true
        pin._glfPin = true

        -- Dark circular border / glow (subtle thin outline)
        local border = pin:CreateTexture(nil, "BACKGROUND")
        border:SetSize(13, 13)
        border:SetPoint("CENTER", pin, "CENTER", 0, 0)
        if border.SetAtlas and pcall(border.SetAtlas, border, "WhiteCircle-RaidBlips") then
            -- Atlas applied
        else
            border:SetTexture("Interface\\Minimap\\PartyRaidBlips")
            border:SetTexCoord(0, 0.125, 0, 0.125)
        end
        border:SetVertexColor(0, 0, 0, 0.65)
        pin.border = border

        -- Inner class-colored dot
        local dot = pin:CreateTexture(nil, "ARTWORK")
        dot:SetSize(11.5, 11.5)
        dot:SetPoint("CENTER", pin, "CENTER", 0, 0)
        if dot.SetAtlas and pcall(dot.SetAtlas, dot, "WhiteCircle-RaidBlips") then
            -- Atlas applied
        else
            dot:SetTexture("Interface\\Minimap\\PartyRaidBlips")
            dot:SetTexCoord(0, 0.125, 0, 0.125)
        end
        pin.dot = dot

        pin:EnableMouse(true)
        pin:SetScript("OnEnter", function(selfPin)
            if not selfPin.data then return end
            local d = selfPin.data
            local cr, cg, cb = GetClassColor(d.class)
            GameTooltip:SetOwner(selfPin, "ANCHOR_RIGHT")
            GameTooltip:AddLine(d.name or "Guild Member", cr, cg, cb)
            if d.level and d.level > 0 then
                GameTooltip:AddLine(string.format("Level %d %s", d.level, d.class or "Character"), 0.9, 0.9, 0.9)
            end
            GameTooltip:AddLine(string.format("%s (%.1f, %.1f)", d.zoneName or "Zone", d.x * 100, d.y * 100), 1, 0.82, 0)
            local guildTag = d.guild or (GLF.GetGuildName and GLF:GetGuildName()) or (L["COMMON_GUILD_MEMBER"] or "Guild Member")
            GameTooltip:AddLine(guildTag, 0.4, 0.8, 1)
            local ago = math.max(0, math.floor(GetTime() - (d.updatedAt or GetTime())))
            if ago >= 20 then
                GameTooltip:AddLine(string.format(L["MAP_UPDATED_AGO"] or "Updated %ds ago", ago), 0.6, 0.6, 0.6)
            else
                GameTooltip:AddLine(L["MAP_LIVE_SYNC"] or "Live coordinate sync", 0.22, 0.85, 0.46)
            end
            GameTooltip:Show()
        end)
        pin:SetScript("OnLeave", function() GameTooltip:Hide() end)

        self.pinPool[index] = pin
    end
    return pin
end

function LocationSyncBridge:GetOrCreateZoneBadge(canvas)
    if self.zoneBadge then
        if canvas and self.zoneBadge:GetParent() ~= canvas then
            self.zoneBadge:SetParent(canvas)
        end
        return self.zoneBadge
    end
    if not WorldMapFrame then return nil end

    local parent = canvas or (WorldMapFrame.GetCanvas and WorldMapFrame:GetCanvas()) or WorldMapFrame.ScrollContainer or WorldMapFrame
    local badge = CreateFrame("Button", nil, nil)
    badge:SetParent(parent)
    badge:SetSize(18, 18)
    badge:SetFrameLevel(parent:GetFrameLevel() + 50)
    badge:EnableMouse(true)
    badge._glfFrame = true

    -- Icon Texture: Silhouette of friends/group (matching OpenMap's BADGE)
    local icon = badge:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(badge)
    if icon.SetAtlas and pcall(icon.SetAtlas, icon, "socialqueuing-icon-group") then
        -- Atlas applied
    else
        icon:SetTexture("Interface\\FriendsFrame\\UI-Toast-FriendOnlineIcon")
    end
    badge.icon = icon

    -- Count FontString: NumberFontNormalSmall placed at BOTTOMRIGHT (matching OpenMap's pin.Count)
    local count = badge:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    count:SetPoint("BOTTOMRIGHT", badge, "BOTTOMRIGHT", 4, -2)
    badge.count = count

    -- Mouseover Tooltip: Zone name header + guild members list (matching OpenMap's ZoneEnter)
    badge:SetScript("OnEnter", function(selfPin)
        if not selfPin.data or not selfPin.data.people or #selfPin.data.people == 0 then return end
        local d = selfPin.data
        GameTooltip:SetOwner(selfPin, "ANCHOR_RIGHT")
        GameTooltip:ClearLines()

        -- Title: Zone Name in Gold (matching OpenMap: 1, 0.82, 0)
        GameTooltip:AddLine(d.zoneName or "Zone", 1, 0.82, 0)

        local maxList = 25
        for i, m in ipairs(d.people) do
            if i > maxList then
                GameTooltip:AddLine(string.format(L["MAP_MORE_MEMBERS"] or "... and %d more", #d.people - maxList), 0.6, 0.6, 0.6)
                break
            end
            local cr, cg, cb = GetClassColor(m.class)
            local leftText = (m.level and m.level > 0) and string.format("%s  %d", m.name, m.level) or m.name
            local rightText = m.guild or (GLF.GetGuildName and GLF:GetGuildName()) or (L["COMMON_GUILD_MEMBER"] or "Guild")
            GameTooltip:AddDoubleLine(leftText, rightText, cr, cg, cb, 0.6, 0.8, 1)
        end
        GameTooltip:Show()
    end)

    badge:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    self.zoneBadge = badge
    return badge
end

-- World Yards -> Zone Map Normalized Coordinates (0..1) Converter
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

LocationSyncBridge.dungeonPinPool = {}
function LocationSyncBridge:GetOrCreateDungeonPin(index, canvas)
    local pin = self.dungeonPinPool[index]
    if not pin then
        pin = CreateFrame("Button", nil, nil)
        pin:SetParent(canvas)
        pin:SetSize(22, 22)
        pin:SetFrameLevel((canvas.GetFrameLevel and canvas:GetFrameLevel() or 10) + 16)
        pin._glfFrame = true
        pin._glfPin = true

        local shadow = pin:CreateTexture(nil, "BACKGROUND")
        shadow:SetSize(26, 26)
        shadow:SetPoint("CENTER", pin, "CENTER", 0, 0)
        shadow:SetTexture("Interface\\Common\\Indicator-Gray")
        shadow:SetVertexColor(0, 0, 0, 0.7)
        pin.shadow = shadow

        local icon = pin:CreateTexture(nil, "ARTWORK")
        icon:SetAllPoints()
        pin.icon = icon

        local hl = pin:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
        hl:SetBlendMode("ADD")
        pin.hl = hl

        pin:EnableMouse(true)
        pin:RegisterForClicks("LeftButtonUp")
        pin:SetScript("OnClick", function(selfPin)
            if selfPin.instances and selfPin.instances[1] then
                local instName = selfPin.instances[1][2]
                local router = GLF.Modules and GLF.Modules.MultimodalRouter
                if router and router.RouteToDungeon then
                    router:RouteToDungeon(instName)
                end
            end
        end)
        pin:SetScript("OnEnter", function(selfPin)
            if not selfPin.instances or #selfPin.instances == 0 then return end
            GameTooltip:SetOwner(selfPin, "ANCHOR_RIGHT")
            GameTooltip:ClearLines()
            for idx, inst in ipairs(selfPin.instances) do
                local mID, name, isRaid, minLvl, maxLvl = inst[1], inst[2], inst[3], inst[4], inst[5]
                local typeTag = isRaid and ("|cffFF6B6B[" .. (L["MAP_RAID_ENTRANCE"] or "Raid") .. "]|r ") or ("|cff38D975[" .. (L["MAP_DUNGEON_ENTRANCE"] or "Dungeon") .. "]|r ")
                GameTooltip:AddLine(typeTag .. "|cffFFD700" .. name .. "|r", 1, 1, 1)
                if minLvl and maxLvl then
                    local lvlText = (minLvl == maxLvl) and string.format("Level %d", minLvl) or string.format("Level %d - %d", minLvl, maxLvl)
                    GameTooltip:AddLine(lvlText, 0.8, 0.8, 0.9)
                end
                if idx < #selfPin.instances then
                    GameTooltip:AddLine(" ")
                end
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cff38D975Bal-klikk:|r Útvonal tervezése a bejárathoz (GPS)!", 0.2, 0.9, 0.4)
            GameTooltip:Show()
        end)
        pin:SetScript("OnLeave", function() GameTooltip:Hide() end)

        self.dungeonPinPool[index] = pin
    end
    return pin
end

LocationSyncBridge.flightPinPool = {}
function LocationSyncBridge:GetOrCreateFlightPin(index, canvas)
    local pin = self.flightPinPool[index]
    if not pin then
        pin = CreateFrame("Button", nil, nil)
        pin:SetParent(canvas)
        pin:SetSize(20, 20)
        pin:SetFrameLevel((canvas.GetFrameLevel and canvas:GetFrameLevel() or 10) + 15)
        pin._glfFrame = true
        pin._glfPin = true

        local shadow = pin:CreateTexture(nil, "BACKGROUND")
        shadow:SetSize(24, 24)
        shadow:SetPoint("CENTER", pin, "CENTER", 0, 0)
        shadow:SetTexture("Interface\\Common\\Indicator-Gray")
        shadow:SetVertexColor(0, 0, 0, 0.6)
        pin.shadow = shadow

        local icon = pin:CreateTexture(nil, "ARTWORK")
        icon:SetAllPoints()
        icon:SetTexture("Interface\\TaxiFrame\\UI-Taxi-Icon-Green")
        pin.icon = icon

        local hl = pin:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
        hl:SetBlendMode("ADD")
        pin.hl = hl

        pin:EnableMouse(true)
        pin:SetScript("OnEnter", function(selfPin)
            if not selfPin.nodeName then return end
            GameTooltip:SetOwner(selfPin, "ANCHOR_RIGHT")
            GameTooltip:ClearLines()
            if selfPin.isKnownFlight then
                GameTooltip:AddLine("|cff38D975" .. tostring(selfPin.nodeName) .. "|r", 1, 1, 1)
                GameTooltip:AddLine((L["MAP_FLIGHT_POINT"] or "Flight Master") .. " — |cff38D975" .. (L["MAP_FLIGHT_KNOWN"] or "Discovered") .. "|r", 0.7, 0.85, 0.7)
            else
                GameTooltip:AddLine("|cffFFB84D" .. tostring(selfPin.nodeName) .. "|r", 1, 1, 1)
                GameTooltip:AddLine((L["MAP_FLIGHT_POINT"] or "Flight Master") .. " — |cffFF9900" .. (L["MAP_FLIGHT_UNKNOWN"] or "Not yet discovered") .. "|r", 0.85, 0.75, 0.6)
            end
            GameTooltip:Show()
        end)
        pin:SetScript("OnLeave", function() GameTooltip:Hide() end)

        self.flightPinPool[index] = pin
    end
    return pin
end

function LocationSyncBridge:UpdateNativeMapOverlay()
    local hideAll = false

    -- 1. If OpenMap is loaded, do not draw our pins/badge (OpenMap handles its own stitched layer)
    if CheckOpenMapLoaded() then
        hideAll = true
    end

    if not WorldMapFrame or not WorldMapFrame:IsShown() then
        hideAll = true
    end

    local mapID = WorldMapFrame and WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    if not mapID or mapID <= 0 then
        hideAll = true
    end

    local canvas = WorldMapFrame and WorldMapFrame.GetCanvas and WorldMapFrame:GetCanvas()
    if not canvas then
        canvas = WorldMapFrame and (WorldMapFrame.ScrollContainer or WorldMapFrame)
    end
    if not canvas then hideAll = true end

    local cW, cH = canvas and canvas:GetWidth(), canvas and canvas:GetHeight()
    if not cW or cW <= 0 or not cH or cH <= 0 then hideAll = true end

    if hideAll then
        if self.zoneCard then self.zoneCard:Hide() end
        if self.zoneBadge then self.zoneBadge:Hide() end
        for _, pin in ipairs(self.pinPool) do pin:Hide() end
        for _, pin in ipairs(self.dungeonPinPool or {}) do pin:Hide() end
        for _, pin in ipairs(self.flightPinPool or {}) do pin:Hide() end
        return
    end

    local now = GetTime()
    local myName = GLF:GetPlayerShortName()
    local zoneMapName = GetZoneName(mapID)

    -- ------------------------------------------------------------------------
    -- SECTION A: Guild Member Live Pins & Zone Presence Badge
    -- ------------------------------------------------------------------------
    local showMembers = (GLF.db and GLF.db.settings and GLF.db.settings.showMapPins ~= false)
    local pinIndex = 0
    local zoneMembers = {}

    if not showMembers then
        if self.zoneBadge then self.zoneBadge:Hide() end
        for _, pin in ipairs(self.pinPool) do pin:Hide() end
    else
        local seenMembers = {}

        -- Clean up stale member locations older than GONE_AFTER (150s / 2.5 min)
        for name, loc in pairs(self.memberLocations) do
            if not loc or not loc.updatedAt or (now - loc.updatedAt) > GONE_AFTER then
                self.memberLocations[name] = nil
            end
        end

        -- Check members with precise coordinates
        for name, loc in pairs(self.memberLocations) do
            if loc and loc.sender and loc.precise and loc.mapID == mapID and not GLF:IsSamePlayer(loc.sender, myName) then
                if not seenMembers[loc.sender] then
                    local ago = now - (loc.updatedAt or now)
                    if ago <= GONE_AFTER then
                        seenMembers[loc.sender] = true
                        pinIndex = pinIndex + 1
                        local pin = self:GetOrCreatePin(pinIndex, canvas)
                        pin.data = {
                            name = loc.sender,
                            class = loc.class,
                            level = loc.level,
                            zoneName = loc.zoneName,
                            x = loc.x,
                            y = loc.y,
                            updatedAt = loc.updatedAt,
                            guild = (GLF.GetGuildName and GLF:GetGuildName()) or (L["COMMON_GUILD_MEMBER"] or "Guild"),
                        }
                        local cr, cg, cb = GetClassColor(loc.class)
                        pin.dot:SetVertexColor(cr, cg, cb, 1)

                        if ago >= 20 then
                            pin:SetAlpha(0.60)
                        else
                            pin:SetAlpha(1.0)
                        end

                        pin:ClearAllPoints()
                        pin:SetPoint("CENTER", canvas, "TOPLEFT", loc.x * cW, -loc.y * cH)
                        pin:Show()

                        table.insert(zoneMembers, {
                            name = loc.sender,
                            class = loc.class,
                            level = loc.level,
                            x = loc.x,
                            y = loc.y,
                            guild = (GLF.GetGuildName and GLF:GetGuildName()) or (L["COMMON_GUILD_MEMBER"] or "Guild"),
                            precise = true,
                        })
                    end
                end
            end
        end

        -- Hide remaining unused member pins
        for i = pinIndex + 1, #self.pinPool do
            self.pinPool[i]:Hide()
        end

        -- Fallback: check roster for members reported in this zone
        local rosterMap = GLF:GetAllGuildRosterMap()
        for _, m in pairs(rosterMap) do
            if m.online and not GLF:IsSamePlayer(m.name, myName) and not seenMembers[m.name] then
                if m.zone and m.zone ~= "" and zoneMapName and zoneMapName ~= "" then
                    if string.lower(m.zone) == string.lower(zoneMapName) then
                        seenMembers[m.name] = true
                        table.insert(zoneMembers, {
                            name = m.name,
                            class = m.class,
                            level = m.level,
                            guild = (GLF.GetGuildName and GLF:GetGuildName()) or (L["COMMON_GUILD_MEMBER"] or "Guild"),
                            precise = false,
                        })
                    end
                end
            end
        end

        -- Render OpenMap-style Zone Badge
        if self.zoneCard then
            self.zoneCard:Hide()
        end

        local badge = self:GetOrCreateZoneBadge(canvas)
        if badge then
            if #zoneMembers == 0 then
                badge:Hide()
            else
                table.sort(zoneMembers, function(a, b)
                    return (a.name or "") < (b.name or "")
                end)

                badge.data = {
                    zoneName = zoneMapName or "Zone",
                    people = zoneMembers,
                }

                badge.count:SetText(#zoneMembers > 1 and tostring(#zoneMembers) or "")
                badge:ClearAllPoints()
                badge:SetPoint("CENTER", canvas, "TOPLEFT", 0.5 * cW, -0.5 * cH)
                badge:Show()
            end
        end
    end

    -- ------------------------------------------------------------------------
    -- SECTION B: Dungeon & Raid Instance Entrances (Toggle: showMapDungeons)
    -- ------------------------------------------------------------------------
    local dungeonPinIndex = 0
    if GLF.db and GLF.db.settings and GLF.db.settings.showMapDungeons ~= false and GLF.WorldMapPOIData and GLF.WorldMapPOIData.instances then
        for _, instEntry in ipairs(GLF.WorldMapPOIData.instances) do
            local mx, my
            if instEntry.map then
                if instEntry.map == mapID then
                    mx, my = instEntry[2], instEntry[3]
                end
            elseif instEntry[1] and instEntry[2] and instEntry[3] then
                mx, my = GetMapXYFromWorld(instEntry[1], instEntry[2], instEntry[3], mapID)
            end
            if mx and my then
                dungeonPinIndex = dungeonPinIndex + 1
                local dPin = self:GetOrCreateDungeonPin(dungeonPinIndex, canvas)
                dPin.instances = instEntry[4]
                local isRaid = false
                for _, inst in ipairs(instEntry[4] or {}) do
                    if inst[3] then isRaid = true break end
                end
                local hasAtlas = (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("dungeon"))
                if hasAtlas then
                    dPin.icon:SetAtlas(isRaid and "raid" or "dungeon")
                else
                    if isRaid then
                        dPin.icon:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
                        dPin.icon:SetTexCoord(0, 1, 0, 1)
                    else
                        dPin.icon:SetTexture("Interface\\Icons\\INV_Misc_Rune_01")
                        dPin.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                    end
                end
                dPin:ClearAllPoints()
                dPin:SetPoint("CENTER", canvas, "TOPLEFT", mx * cW, -my * cH)
                dPin:Show()
            end
        end
    end
    for i = dungeonPinIndex + 1, #(self.dungeonPinPool or {}) do
        self.dungeonPinPool[i]:Hide()
    end

    -- ------------------------------------------------------------------------
    -- SECTION C: Flight Masters / Taxi Nodes (Known vs Undiscovered toggles)
    -- ------------------------------------------------------------------------
    local flightPinIndex = 0
    local sCfg = GLF.db and GLF.db.settings
    local showKnownFM = not sCfg or (sCfg.showMapFlightNodesKnown ~= false)
    local showUnknownFM = not sCfg or (sCfg.showMapFlightNodesUnknown ~= false)
    if (showKnownFM or showUnknownFM) and GLF.WorldMapPOIData and GLF.WorldMapPOIData.flightNodes then
        local _, playerClass = UnitClass("player")
        local playerFaction = UnitFactionGroup("player")
        local isAlliance = (playerFaction == "Alliance")
        local isHorde = (playerFaction == "Horde")
        if not isAlliance and not isHorde then isAlliance = true end
        local ft = GLF.Modules and GLF.Modules.FlightTracker

        for nodeId, node in pairs(GLF.WorldMapPOIData.flightNodes) do
            local allowedFaction = (node[5] == 3) or (isAlliance and node[5] == 1) or (isHorde and node[5] == 2)
            local allowedClass = (not node[6]) or (node[6] == playerClass)
            if allowedFaction and allowedClass and node[2] and node[3] and node[4] then
                local isKnown = (ft and ft.IsFlightKnown and ft:IsFlightKnown(nodeId)) and true or false
                if (isKnown and showKnownFM) or ((not isKnown) and showUnknownFM) then
                    local mx, my = GetMapXYFromWorld(node[2], node[3], node[4], mapID)
                    if mx and my then
                        flightPinIndex = flightPinIndex + 1
                        local fPin = self:GetOrCreateFlightPin(flightPinIndex, canvas)
                        fPin.nodeName = node[1]
                        fPin.isKnownFlight = isKnown
                        if fPin.icon then
                            if isKnown then
                                fPin.icon:SetTexture("Interface\\TaxiFrame\\UI-Taxi-Icon-Green")
                                fPin.icon:SetVertexColor(1, 1, 1, 1)
                            else
                                fPin.icon:SetTexture("Interface\\TaxiFrame\\UI-Taxi-Icon-Yellow")
                                fPin.icon:SetVertexColor(1.0, 0.72, 0.28, 0.82)
                            end
                        end
                        fPin:ClearAllPoints()
                        fPin:SetPoint("CENTER", canvas, "TOPLEFT", mx * cW, -my * cH)
                        fPin:Show()
                    end
                end
            end
        end
    end
    for i = flightPinIndex + 1, #(self.flightPinPool or {}) do
        self.flightPinPool[i]:Hide()
    end
end

local pendingMapRefresh = false
local lastMapUpdate = 0
function LocationSyncBridge:RequestThrottledMapOverlayUpdate()
    if not (WorldMapFrame and WorldMapFrame:IsShown()) then return end
    local now = GetTime()
    if (now - lastMapUpdate) < 1.5 then
        if not pendingMapRefresh then
            pendingMapRefresh = true
            if C_Timer and C_Timer.After then
                C_Timer.After(1.5, function()
                    pendingMapRefresh = false
                    if WorldMapFrame and WorldMapFrame:IsShown() then
                        lastMapUpdate = GetTime()
                        LocationSyncBridge:UpdateNativeMapOverlay()
                    end
                end)
            end
        end
        return
    end
    lastMapUpdate = now
    LocationSyncBridge:UpdateNativeMapOverlay()
end

function LocationSyncBridge:InitNativeMapOverlay()
    if not WorldMapFrame or self._nativeMapHooked then return end
    self._nativeMapHooked = true

    if WorldMapFrame.OnMapChanged then
        hooksecurefunc(WorldMapFrame, "OnMapChanged", function()
            LocationSyncBridge:RequestThrottledMapOverlayUpdate()
        end)
    end

    WorldMapFrame:HookScript("OnShow", function()
        LocationSyncBridge:RequestThrottledMapOverlayUpdate()
    end)

    if WorldMapFrame.OnCanvasScaleChanged then
        hooksecurefunc(WorldMapFrame, "OnCanvasScaleChanged", function()
            LocationSyncBridge:RequestThrottledMapOverlayUpdate()
        end)
    end

    -- Throttled update ticker while map is open (every 1.5 seconds)
    if C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(1.5, function()
            if WorldMapFrame and WorldMapFrame:IsShown() then
                LocationSyncBridge:RequestThrottledMapOverlayUpdate()
            end
        end)
    end
end

-- ============================================================================
-- Module Lifecycle & Event Hooks
-- ============================================================================
function LocationSyncBridge:Init()
    CheckOpenMapLoaded()

    -- Register OpenMapLoc prefix with WoW client
    GLF.Compat.RegisterAddonMessagePrefix(PREFIX)

    -- Register SyncEngine TR_STATE listener for peer travel & flight status
    if GLF.SyncEngine and GLF.SyncEngine.RegisterHandler then
        GLF.SyncEngine:RegisterHandler("TR_STATE", function(engine, body, channel, sender)
            LocationSyncBridge:OnSyncTravelState(body, sender)
        end)
    end

    -- Register Addon Message listener
    GLF:RegisterGameEvent("CHAT_MSG_ADDON", function(_, prefix, text, channel, sender)
        LocationSyncBridge:OnAddonMessage(prefix, text, channel, sender)
    end)

    -- Immediate check on area transitions
    GLF:RegisterGameEvent("ZONE_CHANGED_NEW_AREA", function()
        LocationSyncBridge:OnTick()
    end)

    -- Send L0 on logout or reload
    GLF:RegisterGameEvent("PLAYER_LEAVING_WORLD", function()
        LocationSyncBridge:StopSharing()
    end)

    -- Periodic ticker for coordinates sampling and throttled broadcasts
    if C_Timer and C_Timer.NewTicker then
        self.ticker = C_Timer.NewTicker(TICK_INTERVAL, function()
            LocationSyncBridge:OnTick()
        end)
    end

    -- Initialize native WorldMap pins & zone presence overlay (active when OpenMap is not loaded)
    if WorldMapFrame then
        LocationSyncBridge:InitNativeMapOverlay()
    end
    GLF:RegisterGameEvent("PLAYER_LOGIN", function()
        LocationSyncBridge:InitNativeMapOverlay()
    end)
    GLF:RegisterGameEvent("ADDON_LOADED", function(_, addon)
        if addon == "Blizzard_WorldMap" or WorldMapFrame then
            LocationSyncBridge:InitNativeMapOverlay()
        end
    end)

    GLF:On("GLF_MEMBER_LOCATION_UPDATED", function()
        LocationSyncBridge:RequestThrottledMapOverlayUpdate()
    end)

    GLF:Debug("[LocationSyncBridge] Initialized. OpenMap loaded: " .. tostring(self.isOpenMapPresent))
end
