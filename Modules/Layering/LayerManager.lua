-- ============================================================================
-- Guild Ledger: Forever - Modules/Layering/LayerManager.lua
-- Guild Layer Tracker, Anchor Engine, 1-Click P2P Hop & AutoLayer Bridge
-- ============================================================================

local _, GLF = ...

local LayerManager = {}
GLF.Modules.LayerManager = LayerManager

local peerLayers = {}         -- [shortName] = { layer = 1, zone = "Elwynn Forest", shard = 2334, updatedAt = ts }
local pendingHopTarget = nil  -- { candidates = { ... }, index = 1, timer = ..., targetLayer = 1 }
local isHopping = false
local currentDetectedLayer = 1
local currentShardID = nil
local discoveredShards = {}   -- [shardID] = timestamp

-- ============================================================================
-- Layer Shard Registry (NovaWorldBuffs GUID Mechanics)
-- ============================================================================
function LayerManager:GetDiscoveredShards()
    if GLF.db and GLF.db.factionrealm then
        GLF.db.factionrealm.layerShards = GLF.db.factionrealm.layerShards or {}
        return GLF.db.factionrealm.layerShards
    end
    return discoveredShards
end

function LayerManager:RecordShard(shardID)
    if not shardID or type(shardID) ~= "number" or shardID <= 0 then return end
    local shards = self:GetDiscoveredShards()
    shards[shardID] = time()
    discoveredShards[shardID] = time()

    -- Prune shards older than 36 hours
    local now = time()
    for sId, ts in pairs(shards) do
        if (now - ts) > (36 * 3600) then
            shards[sId] = nil
            discoveredShards[sId] = nil
        end
    end
end

function LayerManager:CalculateLayerFromShard(shardID)
    if not shardID or type(shardID) ~= "number" or shardID <= 0 then
        return currentDetectedLayer or 1
    end

    self:RecordShard(shardID)

    local shards = self:GetDiscoveredShards()
    local sortedShards = {}
    for sId in pairs(shards) do
        table.insert(sortedShards, sId)
    end
    table.sort(sortedShards)

    for idx, sId in ipairs(sortedShards) do
        if sId == shardID then
            return idx
        end
    end

    return 1
end

local function IsSecretValue(v)
    return v ~= nil and ((issecretvalue and issecretvalue(v)) or (canaccessvalue and not canaccessvalue(v))) and true or false
end

local function ExtractShardFromGUID(guid)
    if not guid or IsSecretValue(guid) or type(guid) ~= "string" then return nil end
    if not (guid:find("^Creature%-") or guid:find("^Vehicle%-")) then return nil end
    local unitType, zero, serverID, instanceID, zoneUID, npcID = strsplit("-", guid)
    local zid = tonumber(zoneUID)
    if zid and zid > 0 then
        return zid
    end
    local iid = tonumber(instanceID)
    if iid and iid > 0 then
        return iid
    end
    return nil
end

function LayerManager:ProcessUnitGUID(guid)
    local shard = ExtractShardFromGUID(guid)
    if shard and shard > 0 then
        currentShardID = shard
        local lyr = self:CalculateLayerFromShard(shard)
        if lyr and lyr > 0 and lyr ~= currentDetectedLayer then
            currentDetectedLayer = lyr
            GLF:Emit("GLF_LAYER_CHANGED", currentDetectedLayer)
        end
        return lyr
    end
    return nil
end

function LayerManager:GetCurrentShard()
    return currentShardID
end

-- ============================================================================
-- Layer Detection Engine (AutoLayer -> NovaWorldBuffs -> Live Creature GUID)
-- ============================================================================
function LayerManager:DetectCurrentLayer()
    -- 1. Check NovaWorldBuffs global API if loaded
    if _G.NWB_CurrentLayer and tonumber(_G.NWB_CurrentLayer) and tonumber(_G.NWB_CurrentLayer) > 0 then
        return tonumber(_G.NWB_CurrentLayer)
    end
    if _G.NWB and _G.NWB.currentLayer and tonumber(_G.NWB.currentLayer) and tonumber(_G.NWB.currentLayer) > 0 then
        return tonumber(_G.NWB.currentLayer)
    end

    -- 2. Check AutoLayer
    if AutoLayer and AutoLayer.getCurrentLayer then
        local alLayer = AutoLayer:getCurrentLayer()
        if alLayer and tonumber(alLayer) and tonumber(alLayer) > 0 then
            return tonumber(alLayer)
        end
    end

    -- 3. Check Live Unit GUIDs (Target, Mouseover, NPC, Focus)
    local unitsToCheck = { "target", "mouseover", "npc", "focus" }
    for _, u in ipairs(unitsToCheck) do
        if UnitExists(u) then
            local guid = UnitGUID(u)
            if guid and not IsSecretValue(guid) then
                local lyr = self:ProcessUnitGUID(guid)
                if lyr and lyr > 0 then
                    return lyr
                end
            end
        end
    end

    return currentDetectedLayer or 1
end

function LayerManager:GetCurrentLayer()
    local detected = self:DetectCurrentLayer()
    if detected and detected > 0 and detected ~= currentDetectedLayer then
        currentDetectedLayer = detected
        GLF:Emit("GLF_LAYER_CHANGED", currentDetectedLayer)
    end
    return (currentDetectedLayer and currentDetectedLayer > 0) and currentDetectedLayer or 1
end

-- ============================================================================
-- Lifecycle & Event Listeners
-- ============================================================================
function LayerManager:Init()
    -- Disabled: Blizzard restricted targeted layering and layer-hopping addons on WoW: Forever
    return
end

-- ============================================================================
-- Peer Layer Tracking & Anchor Summary
-- ============================================================================
function LayerManager:RecordPeerLayer(name, layer, zone, shard)
    if not name or name == "" then return end
    local clean = GLF:ShortName(name)
    layer = tonumber(layer) or 0
    if layer <= 0 then return end

    if shard and tonumber(shard) and tonumber(shard) > 0 then
        self:RecordShard(tonumber(shard))
    end

    peerLayers[clean] = {
        layer = layer,
        zone = zone or "",
        shard = shard,
        updatedAt = time(),
    }
    GLF:Emit("GLF_PEER_LAYER_UPDATED")
end

function LayerManager:GetPeerLayer(name)
    if not name then return nil end
    local clean = GLF:ShortName(name)
    local entry = peerLayers[clean]
    if entry and (time() - (entry.updatedAt or 0)) < 1800 then
        return entry.layer
    end
    return nil
end

function LayerManager:GetGuildLayerSummary()
    local myLayer = self:GetCurrentLayer()
    local myName = GLF:GetPlayerShortName()
    local counts = {}
    local membersByLayer = {}
    local totalOnline = 0

    -- Tally local player
    counts[myLayer] = 1
    membersByLayer[myLayer] = { myName }
    totalOnline = 1

    -- Tally online peers
    local online = GLF:GetOnlineGuildMembers() or {}
    for _, m in ipairs(online) do
        local mName = m.name or m
        local cleanM = GLF:ShortName(mName)
        if not GLF:IsSamePlayer(cleanM, myName) then
            local pLayer = self:GetPeerLayer(cleanM)
            if pLayer and pLayer > 0 then
                counts[pLayer] = (counts[pLayer] or 0) + 1
                membersByLayer[pLayer] = membersByLayer[pLayer] or {}
                table.insert(membersByLayer[pLayer], cleanM)
                totalOnline = totalOnline + 1
            end
        end
    end

    -- Find Anchor (layer with greatest number of members)
    local anchorLayer = myLayer
    local maxCount = counts[myLayer] or 1
    for lyr, cnt in pairs(counts) do
        if cnt > maxCount then
            maxCount = cnt
            anchorLayer = lyr
        end
    end

    return {
        playerLayer = myLayer,
        currentShard = currentShardID,
        anchorLayer = anchorLayer,
        anchorCount = maxCount,
        totalTracked = totalOnline,
        isSynced = (myLayer == anchorLayer),
        distribution = counts,
        membersByLayer = membersByLayer,
    }
end

-- ============================================================================
-- Layer Hop Handshake (Disabled per Blizzard policy on targeted layering)
-- ============================================================================
function LayerManager:RequestHopToGuildLayer()
    GLF:Print("|cff8892A0[Guild Layer]|r Layer hopping has been disabled on WoW: Forever.")
end

function LayerManager:TryNextHopCandidate()
end

function LayerManager:ShowLayerHopAssistCard(cleanSender, myLayer)
end

function LayerManager:OnSyncLayerHopRequest(targetLayerStr, sender)
end

function LayerManager:OnSyncLayerHopBusy(reason, sender)
end
