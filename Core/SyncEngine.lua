-- ============================================================================
-- Guild Ledger: Forever - Core/SyncEngine.lua
-- Hybrid Epidemic Gossip Engine (GUILD + Officer WHISPER Fallback)
-- Specifically engineered for WoW: Forever (16001) to survive silent GUILD drops
-- ============================================================================

local _, GLF = ...

local SyncEngine = {}
GLF.SyncEngine = SyncEngine

local PREFIX = GLF.Config.ADDON_PREFIX or "GLF16"
local PREFIX_V2 = GLF.Config.ADDON_PREFIX_V2 or "GLF2"
local MAX_PAYLOAD_CHUNK = 230 -- Safe limit under 255-byte WoW AddonMessage boundary (max 15 B frame header -> 245 B <= 255 B)
local MAX_INBOUND_CHUNKS = 250 -- Generous ~52 KB cap per message (zero legitimate packet loss, blocks malformed flood)
local MAX_INBOUND_BUFFERS = 64 -- Cap concurrent incomplete multi-chunk buffers in RAM

-- Session-long cached guild-member set (O(1) lookup; only lazily rebuilt on GUILD_ROSTER_UPDATE, rate-limited to 30s)
local guildMemberSet = nil
local guildMemberSetDirty = true
local guildMemberSetAt = 0
local function RebuildGuildMemberSet()
    local numMembers = GetNumGuildMembers and GetNumGuildMembers() or 0
    if numMembers <= 0 then return false end
    guildMemberSet = {}
    guildMemberSetDirty = false
    guildMemberSetAt = GetTime and GetTime() or 0
    for i = 1, numMembers do
        local rName = GetGuildRosterInfo(i)
        if rName then
            local s = rName:match("^([^%-]+)") or rName
            guildMemberSet[string.lower(s)] = true
        end
    end
    return true
end

-- Per-sender rate limiter for public non-guild WHISPER invite handshakes (blocks outsider invite-ticket spam)
local inviteWhisperCooldowns = {}
local inviteWhisperCount = 0
local function AllowInviteWhisper(shortSender, kind, cooldownSec)
    if not shortSender or shortSender == "" then return false end
    local now = GetTime and GetTime() or 0
    local k = string.lower(shortSender) .. ":" .. kind
    local last = inviteWhisperCooldowns[k]
    if last and (now - last) < cooldownSec then
        return false
    end
    if inviteWhisperCount >= 120 then
        -- Prune expired entries to keep RAM bounded
        inviteWhisperCount = 0
        for ek, ts in pairs(inviteWhisperCooldowns) do
            if (now - ts) > 60 then
                inviteWhisperCooldowns[ek] = nil
            else
                inviteWhisperCount = inviteWhisperCount + 1
            end
        end
    end
    if not inviteWhisperCooldowns[k] then
        inviteWhisperCount = inviteWhisperCount + 1
    end
    inviteWhisperCooldowns[k] = now
    return true
end

local function IsSenderInGuild(shortSender)
    if not shortSender or shortSender == "" then return false end
    local numMembers = GetNumGuildMembers and GetNumGuildMembers() or 0
    if numMembers <= 0 then
        -- Roster not loaded yet during login: fail-open so legitimate sync packets aren't lost
        return true
    end
    local now = GetTime and GetTime() or 0
    if not guildMemberSet or (guildMemberSetDirty and (now - guildMemberSetAt) >= 30.0) then
        RebuildGuildMemberSet()
    end
    local key = string.lower(shortSender)
    if guildMemberSet and guildMemberSet[key] then return true end
    -- Fallback to persisted guild roster cache (handles freshly logged-in alts before next roster tick)
    local gdb = GLF and GLF.GetGuildDB and GLF:GetGuildDB()
    if gdb and gdb.roster and (gdb.roster[shortSender] or gdb.roster[key]) then
        return true
    end
    return false
end

-- Outbound Throttled Queues (3-tier Priority Queue + Token Bucket Rate Limiter)
local outboundQueueHigh = {}
local outboundQueueNormal = {}
local outboundQueueBulk = {}
local TOKEN_BUCKET_MAX = 8.0          -- Max burst frame capacity
local TOKEN_REFILL_RATE = 1.2         -- Tokens regenerated per second (~0.83s per token sustained)
local currentTokens = TOKEN_BUCKET_MAX
local lastTokenRefillTime = 0

local inboundBuffers = {}
local incomingPacketQueue = {}
local isInCombat = false
local throttleBackoffUntil = 0
local lastFrameSentAt = 0
local lastGuildEchoReceived = 0
local lastGuildBroadcastTime = 0
local pendingWhisperFallbackTimer = nil
local lastInboundCleanup = 0
local outboundMsgSeq = math.random(100, 999)
local recentPeerResponses = {}
local BATCH_SEPARATOR = "##"

-- ============================================================================
-- Lightweight Safe Table Serializer & Escaper (Zero External Dependency)
-- Handles primitives: string, number, boolean, and flat/nested tables
-- ============================================================================
local function EscapeStr(s)
    s = tostring(s or "")
    s = string.gsub(s, "\\", "\\\\")
    s = string.gsub(s, "|", "\\p")
    s = string.gsub(s, ";", "\\s")
    s = string.gsub(s, "=", "\\e")
    s = string.gsub(s, "\n", "\\n")
    return s
end

local UNESCAPE_LOOKUP = {
    ["n"] = "\n",
    ["e"] = "=",
    ["s"] = ";",
    ["p"] = "|",
    ["\\"] = "\\",
}

local function UnescapeStr(s)
    if not s or s == "" then return "" end
    return (string.gsub(s, "\\(.)", UNESCAPE_LOOKUP))
end

-- Encodes a key-value map into a compact wire string: k1=t:v1;k2=t:v2
function SyncEngine:EncodeMap(tbl)
    local parts = {}
    for k, v in pairs(tbl) do
        local vType = type(v)
        local keyStr = EscapeStr(k)
        if vType == "number" then
            table.insert(parts, keyStr .. "=n:" .. tostring(v))
        elseif vType == "boolean" then
            table.insert(parts, keyStr .. "=b:" .. (v and "1" or "0"))
        elseif vType == "string" then
            table.insert(parts, keyStr .. "=s:" .. EscapeStr(v))
        end
    end
    return table.concat(parts, ";")
end

function SyncEngine:DecodeMap(wire)
    local result = {}
    if not wire or wire == "" then return result end
    for entry in string.gmatch(wire, "([^;]+)") do
        local k, t, val = string.match(entry, "^(.-)=([nbs]):(.*)$")
        if k and t then
            local key = UnescapeStr(k)
            if t == "n" then
                result[key] = tonumber(val) or 0
            elseif t == "b" then
                result[key] = (val == "1")
            elseif t == "s" then
                result[key] = UnescapeStr(val)
            end
        end
    end
    return result
end

local HIGH_PRIORITY_TYPES = {
    INSPECT_REQ = true,
    INSPECT_RES = true,
    ARMORY_CHECK = true,
    ARMORY_RELAY = true,
    LFG_SIGN = true,
    LFG_DEC = true,
    RUN_UPSERT = true,
    RUN_SIGNUP = true,
    RUN_DELETE = true,
    LAYER_HOP_REQ = true,
    LAYER_HOP_BUSY = true,
    BANK_CLAIM = true,
    DEV_PUSH = true,
    DEV_PING = true,
    DEV_ECHO = true,
    DEV_PING2 = true,
    DEV_ECHO2 = true,
}

local BULK_PRIORITY_TYPES = {
    PROF = true,
    PROF_REQ = true,
    PROF_RG = true,
    PROF_RG_REQ = true,
    ALT_MAP = true,
    ALT_REQ = true,
    ACH_UNLOCK = true,
    ACH_REQ = true,
    ACH_BATCH = true,
    STATE = true,
    AN_HELLO = true,
    AN_REQ = true,
    AN_DATA = true,
}

local function RefillTokens()
    local now = GetTime()
    if lastTokenRefillTime == 0 then
        lastTokenRefillTime = now
        currentTokens = TOKEN_BUCKET_MAX
        return
    end
    local elapsed = now - lastTokenRefillTime
    if elapsed > 0 then
        currentTokens = math.min(TOKEN_BUCKET_MAX, currentTokens + (elapsed * TOKEN_REFILL_RATE))
        lastTokenRefillTime = now
    end
end

local function RemoveFromQueueByDedupKey(q, dedupKey)
    for i = #q, 1, -1 do
        if q[i].dedupKey == dedupKey then
            table.remove(q, i)
        end
    end
end

local function PopNextOutboundItem()
    -- 1. HIGH priority queue (interactive actions like Inspect, LFG Signup, Layer Hop)
    if #outboundQueueHigh > 0 then
        return table.remove(outboundQueueHigh, 1)
    end
    -- 2. Combat Gating: In combat, NORMAL and BULK queues are completely paused!
    if isInCombat then
        return nil
    end
    -- 3. NORMAL priority queue
    if #outboundQueueNormal > 0 then
        return table.remove(outboundQueueNormal, 1)
    end
    -- 4. BULK priority queue (recipes, achievements, background state sync)
    if #outboundQueueBulk > 0 then
        return table.remove(outboundQueueBulk, 1)
    end
    return nil
end

local function GetTotalOutboundCount()
    if isInCombat then
        return #outboundQueueHigh
    end
    return #outboundQueueHigh + #outboundQueueNormal + #outboundQueueBulk
end

local P2_MESSAGE_TYPES = {
    BANK_REQ = true,
    BANK_DATA = true,
    BANK_CLAIM = true,
    INSPECT_REQ = true,
    INSPECT_RES = true,
    ARMORY_CHECK = true,
    ARMORY_RELAY = true,
    LAYER_HOP_REQ = true,
    LAYER_HOP_BUSY = true,
    DEV_PING2 = true,
    DEV_ECHO2 = true,
    AN_HELLO = true,
    AN_REQ = true,
    TRANSIT_SIGHT = true,
    TRANSIT_REQ = true,
    AN_DATA = true,
    BATCH = true,
    POLICY = true,
    POLICY_REQ = true,
}

-- Legacy GLF16 message types migrated to GLF2 Dual-Stack (compressed via Codec.CompressPayload)
-- While GLF.Config.DUAL_STACK_LEGACY_SEND == true, sends GLF2 first + GLF16 second for <= v1.7.4 compatibility.
local DUAL_STACK_TYPES = {
    STATE = true,
    PROF = true,
    PROF_REQ = true,
    PROF_RG = true,
    PROF_RG_REQ = true,
    ACH_UNLOCK = true,
    ACH_BATCH = true,
    ACH_REQ = true,
    WORDER = true,
    WORDER_REQ = true,
    ALT_MAP = true,
    ALT_REQ = true,
    TX = true,
    TX_REQ = true,
    CAMP = true,
    BADGES = true,
    RUN_UPSERT = true,
    RUN_SIGNUP = true,
    RUN_DELETE = true,
    LOCKOUT = true,
    READY_REQ = true,
    TR_FLIGHT = true,
    TR_SIGHT = true,
    TR_STATE = true,
    RAID_EV = true,
    RAID_SIGN = true,
    QHELP_POST = true,
    QHELP_REM = true,
    QHELP_SYNC = true,
    LFG_G = true,
    LFG_PVP = true,
    LFG_S = true,
    LFG_SIGN = true,
    LFG_DEC = true,
    DEV_PUSH = true,
}

-- Tracks peers confirmed to speak v1.7.5+ GLF2 Dual-Stack (deterministically drops their GLF16 copies)
GLF.peerDualStack = GLF.peerDualStack or {}

-- 15-second content fingerprint cache (zero-marker deduplication safety net for first packet before peerDualStack is known)
local recentPayloads = {}
local recentPayloadCount = 0
local function ComputePayloadFingerprint(sender, msgType, body)
    body = body or ""
    local len = #body
    if len <= 96 then
        return tostring(sender) .. "|" .. tostring(msgType) .. "|" .. body
    end
    -- Fast lightweight hash for long payloads: length + head + tail + sampled byte sum
    local sum = 0
    local step = math.max(1, math.floor(len / 32))
    for i = 1, len, step do
        sum = (sum * 31 + string.byte(body, i)) % 2147483647
    end
    return string.format("%s|%s|%d|%d|%s|%s",
        tostring(sender), tostring(msgType), len, sum,
        string.sub(body, 1, 24), string.sub(body, -24))
end

local function IsDuplicatePayload(sender, msgType, body)
    local now = GetTime and GetTime() or 0
    local fp = ComputePayloadFingerprint(sender, msgType, body)
    local prev = recentPayloads[fp]
    if prev and (now - prev) < 15.0 then
        return true
    end
    if recentPayloadCount >= 250 then
        recentPayloadCount = 0
        for k, ts in pairs(recentPayloads) do
            if (now - ts) >= 15.0 then
                recentPayloads[k] = nil
            else
                recentPayloadCount = recentPayloadCount + 1
            end
        end
    end
    if not recentPayloads[fp] then
        recentPayloadCount = recentPayloadCount + 1
    end
    recentPayloads[fp] = now
    return false
end
SyncEngine._IsDuplicatePayload = IsDuplicatePayload

-- Registry for observer message handlers (RegisterHandler pattern)
SyncEngine.handlers = {}

function SyncEngine:RegisterHandler(msgType, callback)
    if not msgType or not callback then return end
    self.handlers[msgType] = callback
end

-- ============================================================================
-- Transport Layer: Chunking, Deduplication, Strict Rate-Limiting & Combat Protection
-- ============================================================================
local function EnqueueFrame(self, msgType, payloadStr, channel, target, dedupKey, usePrefix)
    local isHigh = HIGH_PRIORITY_TYPES[msgType] and true or false
    local isBulk = BULK_PRIORITY_TYPES[msgType] and true or false
    local targetQueue = isHigh and outboundQueueHigh or (isBulk and outboundQueueBulk or outboundQueueNormal)

    -- Deduplicate queued messages ONLY when an explicit dedupKey is provided (e.g. STATE or PROF)
    -- so individual TX (bank transaction) messages never overwrite each other in the queue!
    if dedupKey then
        RemoveFromQueueByDedupKey(outboundQueueHigh, dedupKey)
        RemoveFromQueueByDedupKey(outboundQueueNormal, dedupKey)
        RemoveFromQueueByDedupKey(outboundQueueBulk, dedupKey)
    end

    outboundMsgSeq = (outboundMsgSeq + 1) % 65536
    local msgId = string.format("%04x%02x", outboundMsgSeq, math.random(1, 255))
    local fullData = msgType .. "|" .. (payloadStr or "")

    local totalChunks = math.max(1, math.ceil(#fullData / MAX_PAYLOAD_CHUNK))
    for i = 1, totalChunks do
        local slice = string.sub(fullData, (i - 1) * MAX_PAYLOAD_CHUNK + 1, i * MAX_PAYLOAD_CHUNK)
        local frame = string.format("%s|%d|%d|%s", msgId, i, totalChunks, slice)
        local entry = {
            frame = frame,
            fullData = fullData,
            msgType = msgType,
            chunkIdx = i,
            totalChunks = totalChunks,
            channel = channel,
            target = target,
            dedupKey = dedupKey,
            prefix = usePrefix,
        }
        table.insert(targetQueue, entry)
    end
end

function SyncEngine:QueueMessage(msgType, payloadStr, channel, target, dedupKey, optPrefix)
    -- If locked by a verified Major Version Sunset (e.g. 1.7.5 in a 2.0.0 guild), stay silent on the network
    if GLF.IsMajorUpdateLocked and GLF:IsMajorUpdateLocked() then
        return
    end
    channel = channel or (IsInGuild() and "GUILD" or "WHISPER")
    if channel == "WHISPER" then
        if not target or type(target) ~= "string" or strtrim(target) == "" or target == "Unknown" then
            return
        end
    end

    local isHigh = HIGH_PRIORITY_TYPES[msgType] and true or false

    if not optPrefix and DUAL_STACK_TYPES[msgType] then
        -- 1. Always enqueue GLF2 (compressed via Codec.CompressPayload) FIRST so v1.7.5+ peers receive P2 first!
        local p2Payload = (GLF.Codec and GLF.Codec.CompressPayload)
            and select(1, GLF.Codec.CompressPayload(payloadStr or ""))
            or ("~R" .. (payloadStr or ""))
        EnqueueFrame(self, msgType, p2Payload, channel, target, dedupKey and (dedupKey .. ":P2") or nil, PREFIX_V2)

        -- 2. Until Sunset (DUAL_STACK_LEGACY_SEND == true), also send GLF16 copy for <= v1.7.4 peers
        --    (Skipped on WHISPER if target is already confirmed to support GLF2 Dual-Stack!)
        if GLF.Config and GLF.Config.DUAL_STACK_LEGACY_SEND ~= false then
            local skipLegacyWhisper = false
            if channel == "WHISPER" and target then
                local shortTarget = (GLF.GetShortName and GLF:GetShortName(target)) or target:match("^([^%-]+)") or target
                if GLF.peerDualStack and (GLF.peerDualStack[shortTarget] or GLF.peerDualStack[target]) then
                    skipLegacyWhisper = true
                end
            end
            if not skipLegacyWhisper then
                EnqueueFrame(self, msgType, payloadStr or "", channel, target, dedupKey and (dedupKey .. ":P1") or nil, PREFIX)
            end
        end
    else
        local usePrefix = optPrefix or (P2_MESSAGE_TYPES[msgType] and PREFIX_V2) or PREFIX
        EnqueueFrame(self, msgType, payloadStr or "", channel, target, dedupKey, usePrefix)
    end

    -- Token Bucket burst: if tokens are available, trigger dispatch immediately (0 ms burst response)!
    RefillTokens()
    if currentTokens >= 1.0 and (not isInCombat or isHigh) then
        self:ProcessQueueTick()
    end
end

-- Time-budgeted incoming packet queue processing (max 2.5ms per frame) to prevent frame drops in 1000-member guilds
local inboundProcessingActive = false
local incomingQueueHead = 1

function SyncEngine:TriggerIncomingProcessing()
    if inboundProcessingActive or incomingQueueHead > #incomingPacketQueue then return end
    inboundProcessingActive = true
    C_Timer.After(0.02, function()
        inboundProcessingActive = false
        self:ProcessIncomingQueueTick()
        if incomingQueueHead <= #incomingPacketQueue then
            self:TriggerIncomingProcessing()
        end
    end)
end

function SyncEngine:ProcessIncomingQueueTick()
    if incomingQueueHead > #incomingPacketQueue then
        incomingPacketQueue = {}
        incomingQueueHead = 1
        return
    end
    local startTime = (debugprofilestop and debugprofilestop()) or (GetTime() * 1000)

    while incomingQueueHead <= #incomingPacketQueue do
        local item = incomingPacketQueue[incomingQueueHead]
        incomingPacketQueue[incomingQueueHead] = nil
        incomingQueueHead = incomingQueueHead + 1

        if item then
            self:HandleCompletePayload(item.full, item.channel, item.sender, item.prefix)
        end

        local elapsed = ((debugprofilestop and debugprofilestop()) or (GetTime() * 1000)) - startTime
        if elapsed >= 2.5 then
            break
        end
    end

    if incomingQueueHead > #incomingPacketQueue then
        incomingPacketQueue = {}
        incomingQueueHead = 1
    end
end

-- Temporarily backs off outbound sync traffic (e.g. on server throttle or disconnect risk)
function SyncEngine:ApplyBackoff(seconds)
    throttleBackoffUntil = math.max(throttleBackoffUntil, GetTime() + (seconds or 2.0))
end

function SyncEngine:ProcessQueueTick()
    if GetTime() < throttleBackoffUntil then return end
    RefillTokens()

    if currentTokens < 1.0 or GetTotalOutboundCount() == 0 then return end

    local item = PopNextOutboundItem()
    if not item then return end

    if item.channel == "GUILD" and not IsInGuild() then
        -- Drop guild packets if not currently in a guild
        return
    elseif item.channel == "WHISPER" then
        if not item.target or type(item.target) ~= "string" or strtrim(item.target) == "" or item.target == "Unknown" then
            return
        end
    end

    local prefixToSend = item.prefix or PREFIX
    local targetQueue = (HIGH_PRIORITY_TYPES[item.msgType] and outboundQueueHigh)
        or (BULK_PRIORITY_TYPES[item.msgType] and outboundQueueBulk)
        or outboundQueueNormal

    -- Packet Coalescing (GLF2 Only): Batch multiple small single-chunk messages with same channel & target
    if prefixToSend == PREFIX_V2 and item.totalChunks == 1 and item.msgType ~= "BATCH" and #targetQueue > 0 then
        local batchedFullData = { item.fullData }
        local totalLen = #item.fullData + 7 -- "BATCH|" + sub-payloads length
        local coalescedIndices = {}

        for q = 1, #targetQueue do
            local cand = targetQueue[q]
            if cand and cand.prefix == PREFIX_V2 and cand.totalChunks == 1 and cand.msgType ~= "BATCH"
               and cand.channel == item.channel and cand.target == item.target then
                local addedLen = #BATCH_SEPARATOR + #cand.fullData
                if (totalLen + addedLen) <= MAX_PAYLOAD_CHUNK then
                    totalLen = totalLen + addedLen
                    table.insert(batchedFullData, cand.fullData)
                    table.insert(coalescedIndices, q)
                    if #batchedFullData >= 5 then break end
                end
            end
        end

        if #batchedFullData > 1 then
            for b = #coalescedIndices, 1, -1 do
                table.remove(targetQueue, coalescedIndices[b])
            end

            outboundMsgSeq = (outboundMsgSeq + 1) % 65536
            local batchMsgId = string.format("%04x%02x", outboundMsgSeq, math.random(1, 255))
            local coalescedPayload = table.concat(batchedFullData, BATCH_SEPARATOR)
            item.frame = string.format("%s|1|1|BATCH|%s", batchMsgId, coalescedPayload)
        end
    end

    lastFrameSentAt = GetTime()
    currentTokens = math.max(0, currentTokens - 1.0)
    GLF.Compat.SendAddonMessage(prefixToSend, item.frame, item.channel, item.target)
end

-- ============================================================================
-- Gossip State Handshake & Whisper Fallback (WoW: Forever 16001 Workaround)
-- ============================================================================
function SyncEngine:BroadcastStateSummary(reason, targetChannel, targetPlayer)
    if not IsInGuild() then return end
    local gdb = GLF:GetGuildDB()
    if not gdb then return end

    -- Login Jitter Storm Protection: Belépési hullámtörő (5-25s random spread for login requests)
    if (reason == "ENTER_WORLD" or reason == "LOGIN") and not targetPlayer then
        if not self._loginJitterScheduled then
            self._loginJitterScheduled = true
            local jitter = math.random(5, 25)
            C_Timer.After(jitter, function()
                self._loginJitterScheduled = false
                if IsInGuild() and not isInCombat then
                    self:BroadcastStateSummary("LOGIN_JITTERED", targetChannel, targetPlayer)
                end
            end)
            return
        end
    end

    -- Safe version broadcast: If DevSuite is running or Master Developer, clamp to public stable release version
    -- so developmental/experimental builds NEVER trigger false update alerts for guild members!
    local broadcastVer = GLF.version or "1.6.3"
    local isDevSuiteLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("GuildLedger_DevSuite"))
        or (IsAddOnLoaded and IsAddOnLoaded("GuildLedger_DevSuite"))
    if isDevSuiteLoaded or (GLF.IsMasterDeveloper and GLF:IsMasterDeveloper()) then
        broadcastVer = GLF.PUBLIC_STABLE_VERSION or "1.6.3"
    end

    local summary = self:EncodeMap({
        ver = broadcastVer,
        txTime = gdb.syncState.lastLedgerTxTime or 0,
        txCount = gdb.syncState.ledgerCount or 0,
        bankBal = gdb.treasury.bankBalanceCopper or 0,
        bankBalTs = gdb.treasury.bankBalanceUpdatedAt or 0,
        campRev = gdb.treasury.activeCampaign.updatedAt or 0,
        raidsRev = gdb.syncState.raidsRev or 0,
        profRev = gdb.syncState.professionsRev or 0,
        ordRev = gdb.syncState.ordersRev or 0,
        altsRev = gdb.syncState.altsRev or 0,
        achRev = (gdb.achievements and gdb.achievements.rev) or 0,
        badgesRev = (gdb.settings and gdb.settings.rankBadgesRev) or 0,
        pol = (GLF.PolicyManager and GLF.PolicyManager:GetStateTag()) or nil,
        layer = (GLF.Modules.LayerManager and GLF.Modules.LayerManager:GetCurrentLayer()) or 1,
        shard = (GLF.Modules.LayerManager and GLF.Modules.LayerManager:GetCurrentShard()) or nil,
        zone = (GetRealZoneText and GetRealZoneText()) or "",
        reason = reason or "HEARTBEAT",
    })

    local channel = targetChannel or (IsInGuild() and "GUILD" or nil)
    if channel then
        self:QueueMessage("STATE", summary, channel, targetPlayer, "STATE:" .. channel)

        -- Automated Packet Loss Detection:
        -- In 1000-member guilds, WoW's server can silently drop GUILD broadcast packets.
        -- Arm a 12s timer: if NO echo/peer response is received over GUILD within 12s,
        -- packet loss has occurred, so fallback to whispering an active online officer!
        if channel == "GUILD" and reason ~= "PERIODIC" and IsInGuild() then
            lastGuildBroadcastTime = GetTime()
            local timeout = GLF.Config.WHISPER_FALLBACK_TIMEOUT or 12
            if pendingWhisperFallbackTimer then
                pendingWhisperFallbackTimer:Cancel()
                pendingWhisperFallbackTimer = nil
            end
            pendingWhisperFallbackTimer = C_Timer.NewTimer(timeout, function()
                pendingWhisperFallbackTimer = nil
                if (lastGuildEchoReceived < lastGuildBroadcastTime) and IsInGuild() then
                    GLF:Debug("GUILD channel packet loss detected (>12s no echo); triggering officer WHISPER fallback!")
                    self:AttemptOfficerWhisperFallback()
                end
            end)
        end
    end
end

function SyncEngine:AttemptOfficerWhisperFallback()
    if not IsInGuild() then return end
    if GLF.db and GLF.db.settings and GLF.db.settings.whisperFallbackEnabled == false then return end

    local myName = GLF:GetPlayerShortName()
    local online = GLF:GetOnlineGuildMembers(true)
    local candidates = {}

    for _, member in ipairs(online) do
        local candName = member.fullName or member.name
        if candName and strtrim(candName) ~= "" and candName ~= "Unknown" and not GLF:IsSamePlayer(candName, myName) and (GLF.IsPlayerOnline and GLF:IsPlayerOnline(candName)) then
            if member.isOfficer then
                table.insert(candidates, 1, candName)
            else
                table.insert(candidates, candName)
            end
        end
    end

    if #candidates > 0 then
        local peer = candidates[1]
        if peer and strtrim(peer) ~= "" and peer ~= "Unknown" then
            GLF:Debug("Triggering officer WHISPER sync fallback with " .. peer)
            self:BroadcastStateSummary("WHISPER_FALLBACK", "WHISPER", peer)
        end
    end
end

-- ============================================================================
-- Incoming Packet Reassembly & Dispatch
-- ============================================================================
function SyncEngine:OnAddonMessage(prefix, text, channel, sender)
    if prefix ~= PREFIX and prefix ~= PREFIX_V2 then return end
    local shortSender = GLF:ShortName(sender)

    -- Legacy client filtering (< v1.6.3 drop protection)
    if GLF:ShouldDropLegacyPackets() then
        local isLegacy = GLF:IsLegacyClient(shortSender)
        if isLegacy then
            local isStatePacket = string.find(text, "|STATE|", 1, true) or string.find(text, "ver=", 1, true)
            local embeddedVer = string.match(text, "ver=s:([^;]+)") or string.match(text, "ver=([^;]+)")
            if embeddedVer and embeddedVer ~= "" then
                GLF:RegisterAddonUser(shortSender, embeddedVer)
            end

            if isStatePacket then
                -- Allow lightweight gossip heartbeat through so the peer is registered as an online addon user
                -- and their outdated version is accurately visible in the UI header.
                -- Note: HandlePeerStateSummary strictly suppresses any outbound delta sync toward legacy peers!
            else
                -- Discard heavy bulk spam (e.g. 7-chunk PROF recipe floods, ALT_MAP, etc.) immediately!
                return
            end
        end
    end

    -- Track Protocol 2 peer capability dynamically
    if prefix == PREFIX_V2 then
        GLF.peerProtoVersion = GLF.peerProtoVersion or {}
        GLF.peerProtoVersion[shortSender] = 2
    end

    if not (GLF.addonUsers and (GLF.addonUsers[shortSender] or GLF.addonUsers[sender])) then
        GLF:RegisterAddonUser(shortSender)
    end
    if GLF.Modules and GLF.Modules.DevSimulator and GLF.Modules.DevSimulator.RecordPacket then
        GLF.Modules.DevSimulator:RecordPacket("IN", channel, shortSender, text, prefix)
    end
    if channel == "GUILD" then
        lastGuildEchoReceived = GetTime()
        -- Cancel pending whisper fallback if GUILD channel is healthy and receiving packets
        if pendingWhisperFallbackTimer and lastGuildEchoReceived >= lastGuildBroadcastTime then
            pendingWhisperFallbackTimer:Cancel()
            pendingWhisperFallbackTimer = nil
        end

        -- Officer Invite Sync: Claimed invite by peer officer
        if string.sub(text, 1, 12) == "INV_CLAIMED:" then
            local claimedAlt = string.match(text, "^INV_CLAIMED:(.+)$")
            if claimedAlt and claimedAlt ~= "" then
                if GLF.UI and GLF.UI.DismissOfficerInviteTicket then
                    GLF.UI:DismissOfficerInviteTicket(claimedAlt)
                end
            end
            return
        end
    elseif channel == "WHISPER" then
        if text == "OPING" or string.sub(text, 1, 9) == "INV_PING:" then
            if not AllowInviteWhisper(shortSender, "PING", 5.0) then return end
            local targetGuild = string.match(text, "^INV_PING:(.+)$")
            self:HandleOfficerInvitePing(targetGuild, shortSender, prefix)
            return
        elseif text == "OPONG" or string.sub(text, 1, 9) == "INV_PONG:" then
            if not AllowInviteWhisper(shortSender, "PONG", 3.0) then return end
            local pongType, pongData = string.match(text, "^INV_PONG:([^:]+):?(.*)$")
            if not pongType then
                pongType = "OK"
                pongData = "Officer"
            end
            self:HandleOfficerInvitePong(pongType, pongData, shortSender, prefix)
            return
        elseif string.sub(text, 1, 8) == "INV_REQ:" then
            if not AllowInviteWhisper(shortSender, "REQ", 30.0) then return end
            local reqGuild, reqMain, reqWhisper = string.match(text, "^INV_REQ:([^:]*):([^:]*):?(.*)$")
            self:HandleOfficerInviteRequest(reqGuild, reqMain, reqWhisper, shortSender, prefix)
            return
        end
        -- Non-invite WHISPER data sync packets must come from an actual guild member
        if not IsSenderInGuild(shortSender) then
            return
        end
    elseif channel ~= "GUILD" then
        -- Ignore spoofed packets on unexpected channels (PARTY/RAID/SAY/YELL)
        return
    end

    local msgId, idxStr, totalStr, chunk = string.match(text, "^([^|]+)|(%d+)|(%d+)|(.*)$")
    if not msgId then return end

    local idx = tonumber(idxStr)
    local total = tonumber(totalStr)
    if not idx or not total or idx < 1 or total < 1 or idx > total or total > MAX_INBOUND_CHUNKS then return end

    local key = shortSender .. ":" .. msgId

    if total == 1 then
        table.insert(incomingPacketQueue, { full = chunk, channel = channel, sender = shortSender, prefix = prefix })
        self:TriggerIncomingProcessing()
        return
    end

    if not inboundBuffers[key] then
        local bufCount = 0
        for _ in pairs(inboundBuffers) do bufCount = bufCount + 1 end
        if bufCount >= MAX_INBOUND_BUFFERS then
            -- Prune stale buffers (>20s inactive) first before rejecting
            local nowT = GetTime()
            for bk, bv in pairs(inboundBuffers) do
                if (nowT - (bv.lastActivity or bv.ts or 0)) > 20 then
                    inboundBuffers[bk] = nil
                    bufCount = bufCount - 1
                end
            end
            if bufCount >= MAX_INBOUND_BUFFERS then
                return
            end
        end
        inboundBuffers[key] = { parts = {}, received = 0, total = total, ts = GetTime(), lastActivity = GetTime() }
    end

    local buf = inboundBuffers[key]
    buf.lastActivity = GetTime()
    if buf.total ~= total then
        buf.total = total
    end

    if not buf.parts[idx] then
        buf.parts[idx] = chunk
        buf.received = buf.received + 1
    end

    -- Strictly verify that EVERY chunk from index 1 to buf.total is received before concatenating
    -- Prevents Lua "invalid value (nil) at index ... in table for 'concat'" errors on packet reordering or drops!
    if buf.received >= buf.total then
        local isComplete = true
        for i = 1, buf.total do
            if not buf.parts[i] then
                isComplete = false
                break
            end
        end

        if isComplete then
            local full = table.concat(buf.parts, "", 1, buf.total)
            inboundBuffers[key] = nil
            table.insert(incomingPacketQueue, { full = full, channel = channel, sender = shortSender, prefix = prefix })
            self:TriggerIncomingProcessing()
        end
    end

    -- Periodic memory cleanup of orphaned/abandoned inbound chunks (>120 seconds of inactivity)
    local now = GetTime()
    if (now - lastInboundCleanup) > 20 then
        lastInboundCleanup = now
        for bKey, bVal in pairs(inboundBuffers) do
            if (now - (bVal.lastActivity or bVal.ts or 0)) > 120 then
                inboundBuffers[bKey] = nil
            end
        end
        -- Clean up expired peer response cooldowns (>60 seconds)
        for peer, ts in pairs(recentPeerResponses) do
            if (now - ts) > 60 then
                recentPeerResponses[peer] = nil
            end
        end
    end
end

-- ============================================================================
-- 3-State Officer Invite Ping/Pong Protocol (Cold Start & Self-Healing Cache)
-- ============================================================================
local lastPingHandledFromSender = {}
local lastInviteReqHandled = {}

function SyncEngine:HandleOfficerInviteRequest(targetGuild, claimedMain, whisperText, senderShort, prefix)
    if not senderShort or senderShort == "" then return end
    local cleanSender = GLF:ShortName(senderShort)

    -- Rate limit: 15s per sender
    local now = GetTime()
    local lastReq = lastInviteReqHandled[cleanSender] or 0
    if (now - lastReq) < 15.0 then
        return
    end
    lastInviteReqHandled[cleanSender] = now

    -- Verify with local roster and AltTracker
    local isVerified, verificationData = false, nil
    if GLF.VerifyInviteRequester then
        isVerified, verificationData = GLF:VerifyInviteRequester(cleanSender, claimedMain)
    end

    local ticketData = {
        altName = cleanSender,
        guildName = targetGuild or (GetGuildInfo("player") or ""),
        claimedMain = claimedMain or "",
        whisperText = whisperText or "",
        isVerified = isVerified,
        rank = verificationData and verificationData.rank or "Member",
        publicNote = verificationData and verificationData.publicNote or "",
        officerNote = verificationData and verificationData.officerNote or "",
        knownAlts = verificationData and verificationData.knownAlts or {},
        timestamp = GetServerTime(),
    }

    if GLF.UI and GLF.UI.ShowOfficerInviteTicket then
        GLF.UI:ShowOfficerInviteTicket(ticketData)
    end
end

function SyncEngine:HandleOfficerInvitePing(targetGuild, senderShort, prefix)
    if not senderShort or senderShort == "" then return end
    if isInCombat then return end

    local now = GetTime()
    local lastHandled = lastPingHandledFromSender[senderShort] or 0
    if (now - lastHandled) < 5 then
        return -- Rate limit: max 1 ping handled every 5 seconds per sender
    end
    lastPingHandledFromSender[senderShort] = now

    local function SendPong(pongText)
        if isInCombat then return end
        if currentTokens >= 1.0 then
            currentTokens = math.max(0, currentTokens - 1.0)
        end
        GLF.Compat.SendAddonMessage(prefix, pongText, "WHISPER", senderShort)
    end

    local myGuild = GetGuildInfo("player")
    if not myGuild or myGuild == "" or myGuild == "Pending-LocalGuild" or myGuild == "Solo-LocalGuild" then
        -- Player is not in any guild -> LEFT
        SendPong("INV_PONG:LEFT")
        return
    end

    if targetGuild and targetGuild ~= "" and targetGuild ~= myGuild then
        -- Player is in a different guild -> LEFT
        SendPong("INV_PONG:LEFT")
        return
    end

    -- Same guild: check genuine invite permissions
    local canInvite = GLF.CanPlayerInviteToGuild and GLF:CanPlayerInviteToGuild()
    if canInvite then
        local myRank = "Officer"
        if GuildControlGetRankName then
            local _, _, rIndex = GetGuildInfo("player")
            if rIndex then
                myRank = GuildControlGetRankName(rIndex + 1) or myRank
            end
        end
        SendPong("INV_PONG:OK:" .. myRank)
    else
        -- Member is in the guild, but does not have invite rights -> REDIRECT to online inviters
        local onlineInviters = GLF.GetOnlineGuildInviters and GLF:GetOnlineGuildInviters(5)
        if onlineInviters and #onlineInviters > 0 then
            local redirectList = table.concat(onlineInviters, ",")
            SendPong("INV_PONG:REDIRECT:" .. redirectList)
        else
            -- No known online inviters available to redirect to
            SendPong("INV_PONG:LEFT")
        end
    end
end

function SyncEngine:HandleOfficerInvitePong(pongType, pongData, senderShort, prefix)
    if not senderShort or senderShort == "" then return end
    local cleanSender = GLF:ShortName(senderShort)

    if pongType == "OK" then
        local rankName = (pongData and pongData ~= "") and pongData or "Officer"

        -- Register active online peer & officer presence
        GLF:RegisterAddonUser(cleanSender)
        GLF.verifiedOfficers = GLF.verifiedOfficers or {}
        GLF.verifiedOfficers[cleanSender] = GetTime()

        -- Update accountGuilds cache
        if GLF.db and GLF.db.accountGuilds then
            for _, gData in pairs(GLF.db.accountGuilds) do
                if gData and gData.inviters then
                    local existing = gData.inviters[cleanSender]
                    if existing then
                        existing.isOnline = true
                        existing.rank = rankName
                        existing.lastOnline = GetServerTime()
                        existing.lastSeen = GetServerTime()
                    else
                        gData.inviters[cleanSender] = {
                            name = cleanSender,
                            rank = rankName,
                            rankIndex = 1,
                            isOnline = true,
                            lastOnline = GetServerTime(),
                            lastSeen = GetServerTime(),
                        }
                    end
                end
            end
        end

        -- Dynamically re-render UI if shown
        if GLF.UI and GLF.UI.guildReqFrame and GLF.UI.guildReqFrame:IsShown() then
            GLF.UI:ShowGuildRequiredPopup()
        end

    elseif pongType == "REDIRECT" then
        -- Remove original sender from inviters cache (no longer has invite rights)
        if GLF.db and GLF.db.accountGuilds then
            for _, gData in pairs(GLF.db.accountGuilds) do
                if gData and gData.inviters then
                    gData.inviters[cleanSender] = nil
                end
            end
        end

        -- Parse comma-separated list of replacement officers
        if pongData and pongData ~= "" then
            for officerName in string.gmatch(pongData, "([^,]+)") do
                officerName = strtrim(officerName)
                if officerName ~= "" then
                    local cleanName = GLF:ShortName(officerName)
                    -- Cache candidate officer
                    if GLF.db and GLF.db.accountGuilds then
                        for _, gData in pairs(GLF.db.accountGuilds) do
                            if gData and gData.inviters and not gData.inviters[cleanName] then
                                gData.inviters[cleanName] = {
                                    name = cleanName,
                                    rank = "Officer",
                                    rankIndex = 1,
                                    isOnline = false,
                                    lastSeen = GetServerTime(),
                                }
                            end
                        end
                    end

                    -- Ping this new candidate immediately if not already pinged in this session
                    if GLF.PingSingleOfficer then
                        GLF:PingSingleOfficer(cleanName)
                    end
                end
            end
        end

        -- Refresh UI
        if GLF.UI and GLF.UI.guildReqFrame and GLF.UI.guildReqFrame:IsShown() then
            GLF.UI:ShowGuildRequiredPopup()
        end

    elseif pongType == "LEFT" then
        -- Sender is no longer in the guild -> remove from inviters cache
        if GLF.db and GLF.db.accountGuilds then
            for _, gData in pairs(GLF.db.accountGuilds) do
                if gData and gData.inviters then
                    gData.inviters[cleanSender] = nil
                end
            end
        end

        if GLF.UI and GLF.UI.guildReqFrame and GLF.UI.guildReqFrame:IsShown() then
            GLF.UI:ShowGuildRequiredPopup()
        end
    end
end

function SyncEngine:HandleCompletePayload(fullData, channel, sender, prefix)
    local myName = GLF:GetPlayerShortName()

    -- Dual-Stack Protocol Header Detection (P:1 Legacy Text, P:2 Modern Binary/Compressed)
    local isP2 = (prefix == PREFIX_V2)
    if string.sub(fullData, 1, 4) == "P:2|" then
        isP2 = true
        fullData = string.sub(fullData, 5)
    elseif string.sub(fullData, 1, 4) == "P:1|" then
        fullData = string.sub(fullData, 5)
    end

    local msgType, body = string.match(fullData, "^([^|]+)|(.*)$")
    if not msgType then return end

    -- GLF2 Dual-Stack decompression & deterministic P2 peer preference
    if isP2 and type(body) == "string" and GLF.Codec and GLF.Codec.DecompressPayload then
        local decoded, hadMarker = GLF.Codec.DecompressPayload(body)
        if hadMarker then
            if sender and sender ~= "" then
                GLF.peerDualStack = GLF.peerDualStack or {}
                GLF.peerDualStack[sender] = true
            end
            if not decoded then
                -- Corrupt or unreadable compressed frame
                return
            end
            body = decoded
        end
    elseif (not isP2) and DUAL_STACK_TYPES[msgType] and sender and GLF.peerDualStack and GLF.peerDualStack[sender] then
        -- Deterministically drop GLF16 duplicate from peers already confirmed on v1.7.5+ GLF2 Dual-Stack
        return
    end

    -- 15-second content fingerprint safety net (prevents duplicate handling before peerDualStack is learned)
    if DUAL_STACK_TYPES[msgType] and IsDuplicatePayload(sender, msgType, body) then
        return
    end

    if sender ~= myName then
        GLF.Database:TouchSyncState(nil, sender)
    end

    local handler = self.handlers[msgType]
    if handler then
        local ok, err = pcall(handler, self, body, channel, sender, isP2)
        if not ok then
            GLF:Debug("Error handling " .. tostring(msgType) .. " from " .. tostring(sender) .. ": " .. tostring(err))
        end
        return
    end

    if isP2 and self.HandleProtocol2Payload then
        return self:HandleProtocol2Payload(msgType, body, channel, sender)
    end
end

function SyncEngine:RegisterDefaultHandlers()
    -- BATCH packet unpacker (Packet Coalescing)
    self:RegisterHandler("BATCH", function(engine, body, channel, sender, isP2)
        if not body or body == "" then return end
        if string.find(body, BATCH_SEPARATOR, 1, true) then
            for subMsg in string.gmatch(body .. BATCH_SEPARATOR, "(.-)" .. BATCH_SEPARATOR) do
                if subMsg and subMsg ~= "" then
                    engine:HandleCompletePayload(subMsg, channel, sender, isP2 and PREFIX_V2 or PREFIX)
                end
            end
        else
            -- Backward compatibility fallback for legacy newline separator
            for subMsg in string.gmatch(body, "([^\n]+)") do
                if subMsg and subMsg ~= "" then
                    engine:HandleCompletePayload(subMsg, channel, sender, isP2 and PREFIX_V2 or PREFIX)
                end
            end
        end
    end)

    -- STATE summary
    self:RegisterHandler("STATE", function(engine, body, channel, sender)
        local peerState = engine:DecodeMap(body)
        if peerState and peerState.ver then
            GLF:RegisterAddonUser(sender, peerState.ver)
        end
        if sender ~= GLF:GetPlayerShortName() then
            engine:HandlePeerStateSummary(peerState, channel, sender)
        end
    end)

    -- Treasury Transactions
    self:RegisterHandler("TX", function(engine, body, channel, sender)
        if GLF.Modules.BankScanner then
            GLF.Modules.BankScanner:OnSyncTransaction(engine:DecodeMap(body), sender)
        end
    end)
    self:RegisterHandler("TX_REQ", function(engine, body, channel, sender)
        if GLF.Modules.BankScanner and GLF.Modules.BankScanner.OnSyncTransactionRequest then
            GLF.Modules.BankScanner:OnSyncTransactionRequest(engine:DecodeMap(body), channel, sender)
        end
    end)

    -- Donation Campaign
    self:RegisterHandler("CAMP", function(engine, body, channel, sender)
        if GLF.Modules.DonateManager then
            GLF.Modules.DonateManager:OnSyncCampaign(engine:DecodeMap(body), sender)
        end
    end)

    -- Group Finder / LFG
    local LFG_POST_TYPES = { LFG_G = true, LFG_PVP = true, LFG_S = true }
    local function HandleLFG(engine, body, channel, sender, _, msgType)
        if LFG_POST_TYPES[msgType] and GLF.HasPermission and not GLF:HasPermission(sender, "LFG_POST") then
            GLF:Debug("RBAC: Dropped " .. tostring(msgType) .. " from unauthorized sender " .. tostring(sender))
            return
        end
        if GLF.Modules.LFGManager then
            GLF.Modules.LFGManager:OnSyncMessage(msgType, engine:DecodeMap(body), sender)
        end
    end
    for _, lfgType in ipairs({ "LFG_G", "LFG_PVP", "LFG_S", "LFG_SIGN", "LFG_DEC" }) do
        local mType = lfgType
        self:RegisterHandler(mType, function(engine, body, channel, sender, isP2)
            HandleLFG(engine, body, channel, sender, isP2, mType)
        end)
    end

    -- Scheduled Runs (Pre-scheduled Dungeon & PvP Runs)
    self:RegisterHandler("RUN_UPSERT", function(engine, body, channel, sender)
        if GLF.HasPermission and not GLF:HasPermission(sender, "RUN_SCHEDULE") then
            GLF:Debug("RBAC: Dropped RUN_UPSERT from unauthorized sender " .. tostring(sender))
            return
        end
        if GLF.Modules.ScheduledRunsManager then
            GLF.Modules.ScheduledRunsManager:OnSyncRunUpsert(body, sender)
        end
    end)
    self:RegisterHandler("RUN_SIGNUP", function(engine, body, channel, sender)
        if GLF.Modules.ScheduledRunsManager then
            GLF.Modules.ScheduledRunsManager:OnSyncSignUp(body, sender)
        end
    end)
    self:RegisterHandler("RUN_DELETE", function(engine, body, channel, sender)
        if GLF.Modules.ScheduledRunsManager then
            GLF.Modules.ScheduledRunsManager:OnSyncDelete(body, sender)
        end
    end)

    -- Quest Help
    for _, qType in ipairs({ "QHELP_POST", "QHELP_REM", "QHELP_SYNC" }) do
        local mType = qType
        self:RegisterHandler(mType, function(engine, body, channel, sender)
            if mType == "QHELP_POST" and GLF.HasPermission and not GLF:HasPermission(sender, "QHELP_POST") then
                GLF:Debug("RBAC: Dropped QHELP_POST from unauthorized sender " .. tostring(sender))
                return
            end
            if GLF.Modules.QuestHelpManager then
                GLF.Modules.QuestHelpManager:OnSyncMessage(mType, engine:DecodeMap(body), sender)
            end
        end)
    end

    -- Raid Lockouts & Readiness
    self:RegisterHandler("LOCKOUT", function(engine, body, channel, sender)
        if GLF.Modules.LockoutScanner then
            GLF.Modules.LockoutScanner:OnSyncLockout(engine:DecodeMap(body), sender)
        end
    end)
    self:RegisterHandler("READY_REQ", function(engine, body, channel, sender)
        if GLF.Modules.LockoutScanner and GLF.Modules.LockoutScanner.OnSyncReadinessRequest then
            GLF.Modules.LockoutScanner:OnSyncReadinessRequest(engine:DecodeMap(body), channel, sender)
        end
    end)

    -- Raid Calendar
    for _, rType in ipairs({ "RAID_EV", "RAID_SIGN" }) do
        local mType = rType
        self:RegisterHandler(mType, function(engine, body, channel, sender)
            if mType == "RAID_EV" and GLF.HasPermission and not GLF:HasPermission(sender, "RAID_MANAGE") then
                GLF:Debug("RBAC: Dropped RAID_EV from unauthorized sender " .. tostring(sender))
                return
            end
            if GLF.Modules.RaidCalendar then
                GLF.Modules.RaidCalendar:OnSyncMessage(mType, engine:DecodeMap(body), sender)
            end
        end)
    end

    -- Professions & Recipes
    self:RegisterHandler("PROF", function(engine, body, channel, sender)
        if GLF.Modules.RecipeScanner then
            GLF.Modules.RecipeScanner:OnSyncProfession(engine:DecodeMap(body), sender)
        end
    end)
    self:RegisterHandler("PROF_REQ", function(engine, body, channel, sender)
        if GLF.Modules.RecipeScanner then
            GLF.Modules.RecipeScanner:OnSyncProfessionRequest(engine:DecodeMap(body), channel, sender)
        end
    end)
    self:RegisterHandler("PROF_RG", function(engine, body, channel, sender)
        if GLF.Modules.RecipeScanner and GLF.Modules.RecipeScanner.OnSyncRecipeReagents then
            GLF.Modules.RecipeScanner:OnSyncRecipeReagents(engine:DecodeMap(body), sender)
        end
    end)
    self:RegisterHandler("PROF_RG_REQ", function(engine, body, channel, sender)
        if GLF.Modules.RecipeScanner and GLF.Modules.RecipeScanner.OnSyncRecipeReagentsRequest then
            GLF.Modules.RecipeScanner:OnSyncRecipeReagentsRequest(engine:DecodeMap(body), channel, sender)
        end
    end)

    -- Work Orders
    self:RegisterHandler("WORDER", function(engine, body, channel, sender)
        if GLF.Modules.WorkOrders then
            local decoded = engine:DecodeMap(body)
            local isRemoval = decoded and (decoded.remove or decoded.status == "REMOVED")
            if not isRemoval and GLF.HasPermission then
                if not GLF:HasPermission(sender, "WORDER_POST") then
                    GLF:Debug("RBAC: Dropped WORDER from unauthorized sender " .. tostring(sender))
                    return
                end
                if decoded and decoded.requester and decoded.requester ~= "" and not GLF:HasPermission(decoded.requester, "WORDER_POST") then
                    GLF:Debug("RBAC: Dropped WORDER for restricted requester " .. tostring(decoded.requester))
                    return
                end
            end
            GLF.Modules.WorkOrders:OnSyncWorkOrder(decoded, sender)
        end
    end)
    self:RegisterHandler("WORDER_REQ", function(engine, body, channel, sender)
        if GLF.Modules.WorkOrders and GLF.Modules.WorkOrders.OnSyncWorkOrderRequest then
            GLF.Modules.WorkOrders:OnSyncWorkOrderRequest(engine:DecodeMap(body), channel, sender)
        end
    end)

    -- Alt Manager
    self:RegisterHandler("ALT_MAP", function(engine, body, channel, sender)
        if GLF.Modules.AltManager then
            GLF.Modules.AltManager:OnSyncAltMap(engine:DecodeMap(body), sender)
        end
    end)
    self:RegisterHandler("ALT_REQ", function(engine, body, channel, sender)
        if GLF.Modules.AltManager and engine:IsDesignatedResponder(sender) then
            GLF.Modules.AltManager:BroadcastAllAltMappings("WHISPER", sender)
        end
    end)

    -- Achievements
    self:RegisterHandler("ACH_UNLOCK", function(engine, body, channel, sender)
        if GLF.Modules.AchievementManager then
            GLF.Modules.AchievementManager:OnSyncUnlock(engine:DecodeMap(body), sender)
        end
    end)
    self:RegisterHandler("ACH_REQ", function(engine, body, channel, sender)
        if GLF.Modules.AchievementManager then
            GLF.Modules.AchievementManager:OnSyncRequest(engine:DecodeMap(body), channel, sender)
        end
    end)
    self:RegisterHandler("ACH_BATCH", function(engine, body, channel, sender)
        if GLF.Modules.AchievementManager then
            GLF.Modules.AchievementManager:OnSyncBatch(engine:DecodeMap(body), sender)
        end
    end)

    -- Badges
    self:RegisterHandler("BADGES", function(engine, body, channel, sender)
        if channel == "GUILD" and GLF.HasPermission and not GLF:HasPermission(sender, "BADGE_EDIT") then
            GLF:Debug("RBAC: Dropped BADGES broadcast from unauthorized sender " .. tostring(sender))
            return
        end
        engine:OnSyncRankBadges(engine:DecodeMap(body), sender)
    end)

    -- RBAC Guild Policy (GLF2-only, GM/Officer direct or 3-Peer Quorum verified)
    self:RegisterHandler("POLICY", function(engine, body, channel, sender)
        if engine.OnSyncPolicy then
            engine:OnSyncPolicy(body, channel, sender)
        end
    end)
    self:RegisterHandler("POLICY_REQ", function(engine, body, channel, sender)
        if engine.OnSyncPolicyRequest then
            engine:OnSyncPolicyRequest(body, channel, sender)
        end
    end)

    -- Layer Hopping
    self:RegisterHandler("LAYER_HOP_REQ", function(engine, body, channel, sender)
        if GLF.Modules.LayerManager and GLF.Modules.LayerManager.OnSyncLayerHopRequest then
            GLF.Modules.LayerManager:OnSyncLayerHopRequest(body, sender)
        end
    end)
    self:RegisterHandler("LAYER_HOP_BUSY", function(engine, body, channel, sender)
        if GLF.Modules.LayerManager and GLF.Modules.LayerManager.OnSyncLayerHopBusy then
            GLF.Modules.LayerManager:OnSyncLayerHopBusy(body, sender)
        end
    end)

    -- Inspect
    self:RegisterHandler("INSPECT_REQ", function(engine, body, channel, sender)
        if GLF.UI and GLF.UI.InspectModal and GLF.UI.InspectModal.OnSyncInspectRequest then
            GLF.UI.InspectModal:OnSyncInspectRequest(sender)
        end
    end)
    self:RegisterHandler("INSPECT_RES", function(engine, body, channel, sender)
        if GLF.UI and GLF.UI.InspectModal and GLF.UI.InspectModal.OnSyncInspectResponse then
            GLF.UI.InspectModal:OnSyncInspectResponse(body, sender)
        end
    end)
    self:RegisterHandler("ARMORY_CHECK", function(engine, body, channel, sender)
        if GLF.ArmoryCrawler and GLF.ArmoryCrawler.OnSyncArmoryCheck then
            GLF.ArmoryCrawler:OnSyncArmoryCheck(body, sender, channel)
        end
    end)
    self:RegisterHandler("ARMORY_RELAY", function(engine, body, channel, sender)
        if GLF.ArmoryCrawler and GLF.ArmoryCrawler.OnSyncArmoryRelay then
            GLF.ArmoryCrawler:OnSyncArmoryRelay(body, sender, channel)
        end
    end)

    -- Remote Guild Bank
    self:RegisterHandler("BANK_REQ", function(engine, body, channel, sender)
        if GLF.Modules.RemoteGuildBank and GLF.Modules.RemoteGuildBank.OnSyncBankRequest then
            GLF.Modules.RemoteGuildBank:OnSyncBankRequest(body, sender)
        end
    end)
    self:RegisterHandler("BANK_CLAIM", function(engine, body, channel, sender)
        if GLF.Modules.RemoteGuildBank and GLF.Modules.RemoteGuildBank.OnSyncBankClaim then
            GLF.Modules.RemoteGuildBank:OnSyncBankClaim(body, sender)
        end
    end)
    self:RegisterHandler("BANK_DATA", function(engine, body, channel, sender)
        if GLF.Modules.RemoteGuildBank and GLF.Modules.RemoteGuildBank.OnSyncBankData then
            GLF.Modules.RemoteGuildBank:OnSyncBankData(body, sender)
        end
    end)

    -- Dev Push & Echo
    self:RegisterHandler("DEV_PUSH", function(engine, body, channel, sender)
        engine:OnSyncDevPush(engine:DecodeMap(body), channel, sender)
    end)
    self:RegisterHandler("DEV_PING", function(engine, body, channel, sender)
        if GLF.Modules.DevSimulator and GLF.Modules.DevSimulator.OnSyncDevMessage then
            GLF.Modules.DevSimulator:OnSyncDevMessage("DEV_PING", engine:DecodeMap(body), channel, sender)
        end
    end)
    self:RegisterHandler("DEV_ECHO", function(engine, body, channel, sender)
        if GLF.Modules.DevSimulator and GLF.Modules.DevSimulator.OnSyncDevMessage then
            GLF.Modules.DevSimulator:OnSyncDevMessage("DEV_ECHO", engine:DecodeMap(body), channel, sender)
        end
    end)
    self:RegisterHandler("DEV_PING2", function(engine, body, channel, sender)
        if GLF.Modules.DevSimulator and GLF.Modules.DevSimulator.OnSyncDevMessage then
            GLF.Modules.DevSimulator:OnSyncDevMessage("DEV_PING2", engine:DecodeMap(body), channel, sender)
        end
    end)
    self:RegisterHandler("DEV_ECHO2", function(engine, body, channel, sender)
        if GLF.Modules.DevSimulator and GLF.Modules.DevSimulator.OnSyncDevMessage then
            GLF.Modules.DevSimulator:OnSyncDevMessage("DEV_ECHO2", engine:DecodeMap(body), channel, sender)
        end
    end)

    -- Transit Timetable Synchronization (Protocol 2)
    self:RegisterHandler("TRANSIT_SIGHT", function(engine, body, channel, sender)
        if GLF.Modules.TransitManager and GLF.Modules.TransitManager.OnSyncTransitSighting then
            GLF.Modules.TransitManager:OnSyncTransitSighting(engine:DecodeMap(body), sender)
        end
    end)
    self:RegisterHandler("TRANSIT_REQ", function(engine, body, channel, sender)
        if GLF.Modules.TransitManager and GLF.Modules.TransitManager.OnSyncTransitRequest then
            GLF.Modules.TransitManager:OnSyncTransitRequest(engine:DecodeMap(body), channel, sender)
        end
    end)
end

-- ============================================================================
-- Master Developer Remote Push Notification & Remote Command Engine
-- ============================================================================
function SyncEngine:BroadcastDevPush(payload)
    if not payload then return end
    local encoded = self:EncodeMap(payload)
    self:QueueMessage("DEV_PUSH", encoded, "GUILD", nil, "DEV_PUSH")
end

function SyncEngine:OnSyncDevPush(data, channel, sender)
    if not data or not sender then return end
    local cleanSender = GLF:ShortName(sender)

    -- Strict verification: Must be recognized developer or current player if Master Dev
    if not (GLF:IsDeveloperName(cleanSender) or (cleanSender == GLF:GetPlayerShortName() and GLF.IsMasterDeveloper and GLF:IsMasterDeveloper())) then
        GLF:Debug("Unauthorized DEV_PUSH dropped from: " .. tostring(sender))
        return
    end

    local title = data.title or "Developer Notice"
    local text = data.text or ""
    local urgency = data.urgency or "INFO"
    local sound = data.sound or "RAID_WARNING"

    -- 1. Display elegant in-game floating toast
    if GLF.UI and GLF.UI.ShowNotificationToast then
        GLF.UI:ShowNotificationToast(title, text, "Interface\\Icons\\inv_misc_summerfest_brazierblue")
    end

    -- 2. Display high-contrast banner in default chat frame
    local color = (urgency == "CRITICAL" and "|cffFF4444") or (urgency == "WARN" and "|cffFFD700") or "|cff00E5FF"
    DEFAULT_CHAT_FRAME:AddMessage(string.format("%s|TInterface\\Icons\\inv_misc_summerfest_brazierblue:14:14:0:0|t [%s - %s]|r %s", color, title, cleanSender, text))

    -- 3. Audio alert
    if sound and PlaySound then
        if sound == "RAID_WARNING" and SOUNDKIT and SOUNDKIT.RAID_WARNING then
            PlaySound(SOUNDKIT.RAID_WARNING)
        else
            pcall(PlaySound, sound)
        end
    end
end

local lastDeltaPushTime = 0

-- ============================================================================
-- RBAC Guild Policy Sync (Passive STATE Gossip + GM/Officer Direct + 3-Peer Quorum)
-- ============================================================================
local POLICY_QUORUM_MIN_PEERS = 3
local policyQuorumVotes = {}      -- [tag ("rev:hash6")] = { [lowerSender] = true }
local verifiedPolicyQuorum = {}   -- [tag ("rev:hash6")] = true (reached 3+ distinct guild peers)
local policyReqCooldowns = {}     -- [tag ("rev:hash6")] = lastReqTime (30s anti-spam)
local policyServeCooldowns = {}   -- [lowerSender] = lastServeTime (15s anti-flood)

function SyncEngine:BroadcastPolicy(targetChannel, targetPlayer)
    if not GLF.PolicyManager then return end
    local wire = GLF.PolicyManager:SerializePolicy()
    if not wire or wire == "" then return end
    local payload = (GLF.Codec and GLF.Codec.CompressPayload)
        and select(1, GLF.Codec.CompressPayload(wire))
        or ("~R" .. wire)
    local ch = targetChannel or (IsInGuild() and "GUILD" or nil)
    if not ch then return end
    self:QueueMessage("POLICY", payload, ch, targetPlayer, "POLICY:" .. ch .. ":" .. tostring(targetPlayer or ""), PREFIX_V2)
end

function SyncEngine:RequestPolicy(targetPlayer, expectedTag)
    if not targetPlayer or targetPlayer == "" then return end
    if GLF:IsSamePlayer(targetPlayer, GLF:GetPlayerShortName()) then return end
    local now = GetTime()
    local cdKey = tostring(expectedTag or "any")
    if policyReqCooldowns[cdKey] and (now - policyReqCooldowns[cdKey]) < 30 then
        return
    end
    policyReqCooldowns[cdKey] = now
    self:QueueMessage("POLICY_REQ", tostring(expectedTag or ""), "WHISPER", targetPlayer, "POLICY_REQ:" .. cdKey, PREFIX_V2)
end

function SyncEngine:ObservePeerPolicyTag(polTag, sender)
    if not (GLF.PolicyManager and polTag and polTag ~= "" and sender and sender ~= "") then return end
    if GLF:IsSamePlayer(sender, GLF:GetPlayerShortName()) then return end

    local peerRev, peerHash = GLF.PolicyManager:ParseStateTag(polTag)
    if peerRev <= 0 or peerHash == "" then return end

    local curPol = GLF.PolicyManager:GetPolicy()
    local ourRev = math.floor(tonumber(curPol and curPol.rev) or 0)
    if peerRev <= ourRev then return end

    local canonicalTag = tostring(peerRev) .. ":" .. peerHash
    local isAuthority = (GLF.IsNameOfficerOrGM and GLF:IsNameOfficerOrGM(sender)) or false
    if isAuthority then
        -- GM or Officer has newer policy -> request immediately via 1-shot WHISPER
        self:RequestPolicy(sender, canonicalTag)
        return
    end

    -- Regular member: accumulate distinct guild peer votes for this exact rev:hash6
    local lowerSender = string.lower((GLF.ShortName and GLF:ShortName(sender)) or sender)
    local votes = policyQuorumVotes[canonicalTag]
    if not votes then
        -- Bound memory: keep at most 16 tracked candidate tags
        local tagCount = 0
        for _ in pairs(policyQuorumVotes) do tagCount = tagCount + 1 end
        if tagCount >= 16 then policyQuorumVotes = {} end
        votes = {}
        policyQuorumVotes[canonicalTag] = votes
    end
    votes[lowerSender] = true

    local distinctCount = 0
    for _ in pairs(votes) do distinctCount = distinctCount + 1 end
    if distinctCount >= POLICY_QUORUM_MIN_PEERS then
        verifiedPolicyQuorum[canonicalTag] = true
        self:RequestPolicy(sender, canonicalTag)
    end
end

function SyncEngine:OnSyncPolicy(body, channel, sender)
    if not (GLF.PolicyManager and body and body ~= "") then return end
    local parsed = GLF.PolicyManager:DeserializePolicy(body)
    local isQuorum = false
    if parsed then
        local tag = tostring(parsed.rev) .. ":" .. tostring(parsed.hash)
        isQuorum = (verifiedPolicyQuorum[tag] == true)
    end
    local applied = GLF.PolicyManager:ApplyIncomingPolicy(body, sender, isQuorum)
    if applied then
        policyQuorumVotes = {}
    end
end

function SyncEngine:OnSyncPolicyRequest(body, channel, sender)
    if not (GLF.PolicyManager and sender and sender ~= "") then return end
    if GLF:IsSamePlayer(sender, GLF:GetPlayerShortName()) then return end
    local pol = GLF.PolicyManager:GetPolicy()
    if not pol or (tonumber(pol.rev) or 0) <= 0 then return end

    local now = GetTime()
    local lowerSender = string.lower((GLF.ShortName and GLF:ShortName(sender)) or sender)
    if policyServeCooldowns[lowerSender] and (now - policyServeCooldowns[lowerSender]) < 15 then
        return
    end
    policyServeCooldowns[lowerSender] = now
    self:BroadcastPolicy("WHISPER", sender)
end

-- Deterministically selects whether this client is among the top designated responders for a peer's state handshake
-- (Prevents 100+ clients simultaneously replying to a newly logged-in member!)
function SyncEngine:IsDesignatedResponder(peerName)
    local myName = GLF:GetPlayerShortName()
    if GLF:IsSamePlayer(peerName, myName) then return false end

    local online = GLF:GetOnlineGuildMembers()
    local numOnline = (online and #online) or 1
    if numOnline <= 3 then
        return true
    end

    -- Deterministic hash selector: hash(peerName + myName)
    local score = tonumber(string.sub(GLF:HashString(peerName .. ":" .. myName), 1, 4), 16) or 0

    -- Officers get prioritized, but dynamically filtered so 15 online officers don't all storm the peer!
    if GLF:IsPlayerOfficerOrGM() then
        local numOnlineOfficers = 0
        if online then
            for _, m in ipairs(online) do
                if m.rankIndex and m.rankIndex <= 1 then
                    numOnlineOfficers = numOnlineOfficers + 1
                end
            end
        end
        if numOnlineOfficers <= 2 then
            return true
        end
        local officerMod = math.max(2, math.floor(numOnlineOfficers / 2))
        return (score % officerMod) == 0
    end

    -- Scale modulo dynamically with guild size:
    -- In 50-member guild: mod = 16 (~3 responders)
    -- In 200-member guild: mod = 66 (~3 responders)
    -- In 1000-member guild: mod = 333 (~3 responders)
    local mod = math.max(4, math.floor(numOnline / 3))
    return (score % mod) == 0
end

-- Compare peer's state summary with ours and push missing data with random jitter
function SyncEngine:HandlePeerStateSummary(peerState, channel, sender)
    if isInCombat then return end
    if GLF:ShouldDropLegacyPackets() and GLF:IsLegacyClient(sender) then
        return
    end
    local gdb = GLF:GetGuildDB()
    if not gdb then return end

    -- Update live Guild Bank balance if the peer scanned the bank more recently than we did
    local peerBalTs = tonumber(peerState.bankBalTs) or 0
    local peerBal = tonumber(peerState.bankBal) or 0
    if peerBalTs > (gdb.treasury.bankBalanceUpdatedAt or 0) and peerBal >= 0 then
        gdb.treasury.bankBalanceCopper = peerBal
        gdb.treasury.bankBalanceUpdatedAt = peerBalTs
        GLF:Emit("GLF_LEDGER_UPDATED")
    end

    -- Guild Layer Tracking
    if GLF.Modules and GLF.Modules.LayerManager and peerState.layer then
        GLF.Modules.LayerManager:RecordPeerLayer(sender, peerState.layer, peerState.zone, peerState.shard)
    end

    -- Passive RBAC Policy Quorum & GM/Officer Catch-Up Observer (runs on every client, zero storm)
    if peerState.pol and self.ObservePeerPolicyTag then
        self:ObservePeerPolicyTag(peerState.pol, sender)
    end

    -- In large guilds, only designated responders push deltas to prevent response storms
    if not self:IsDesignatedResponder(sender) then
        return
    end

    -- Local response suppression: prevent this client from repeatedly pushing deltas to the same sender within 25s
    local now = GetTime()
    if recentPeerResponses[sender] and (now - recentPeerResponses[sender]) < 25 then
        return
    end
    recentPeerResponses[sender] = now

    -- Throttle outbound delta pushes to at most once every 60 seconds
    if (now - lastDeltaPushTime) < 60 then
        return
    end

    -- Whisper-First Targeted Delta Sync:
    -- Catching up a peer who is behind should NEVER flood the entire GUILD channel.
    -- All delta responses (Bank TX, Campaign, Achievements, Badges, Professions, Alts)
    -- are delivered strictly via WHISPER to the requesting peer!
    if not sender or sender == "" or sender == "Unknown" or GLF:IsSamePlayer(sender, GLF:GetPlayerShortName()) then
        return
    end

    local replyChannel = "WHISPER"
    local replyTarget = sender

    -- Dynamic Adaptive Jitter: scales with online peers so responses naturally disperse across time
    -- (10 online = ~1.5 - 3.5s, 100 online = ~2.0 - 5.5s, 1000+ online = ~3.0 - 11.0s)
    local onlineCount = (GLF.GetOnlineGuildMembers and #GLF:GetOnlineGuildMembers()) or 1
    local baseJitter = 1.0 + math.min(2.0, onlineCount * 0.01)
    local spreadJitter = 2.0 + math.min(8.0, onlineCount * 0.03)
    local jitter = baseJitter + (math.random() * spreadJitter)

    C_Timer.After(jitter, function()
        if isInCombat then return end
        -- Re-verify suppression: if another peer already pushed a delta during our jitter window, stay silent!
        if (GetTime() - lastDeltaPushTime) < 55 then return end
        lastDeltaPushTime = GetTime()

        -- 1. Campaign Sync
        local ourCampRev = gdb.treasury.activeCampaign.updatedAt or 0
        if ourCampRev > (peerState.campRev or 0) and GLF.Modules.DonateManager then
            GLF.Modules.DonateManager:BroadcastCampaign(replyChannel, replyTarget)
        end

        -- 2. Recent Bank Transactions Delta
        local ourTxTime = gdb.syncState.lastLedgerTxTime or 0
        local ourTxCount = gdb.syncState.ledgerCount or 0
        local peerTxCount = tonumber(peerState.txCount) or 0
        local peerTxTime = tonumber(peerState.txTime) or 0
        if (ourTxTime > peerTxTime or ourTxCount > peerTxCount) and GLF.Modules.BankScanner then
            GLF.Modules.BankScanner:BroadcastRecentTransactions(peerTxTime, replyChannel, replyTarget, (peerTxCount < ourTxCount - 2))
        elseif (peerTxCount > ourTxCount or peerTxTime > ourTxTime) and GLF.Modules.BankScanner then
            GLF.Modules.BankScanner:RequestRecentTransactions(sender)
        end

        -- 3. Guild Alt Mappings Sync
        local ourAltsRev = gdb.syncState.altsRev or 0
        local peerAltsRev = tonumber(peerState.altsRev) or 0
        if ourAltsRev > peerAltsRev and GLF.Modules.AltManager then
            GLF.Modules.AltManager:BroadcastAllAltMappings(replyChannel, replyTarget)
        elseif peerAltsRev > ourAltsRev and GLF.Modules.AltManager then
            GLF.Modules.AltManager:RequestAltMappings(sender)
        end

        -- 4. Guild Achievements Sync
        local ourAchRev = (gdb.achievements and gdb.achievements.rev) or 0
        local peerAchRev = tonumber(peerState.achRev) or 0
        if ourAchRev > peerAchRev and GLF.Modules.AchievementManager then
            GLF.Modules.AchievementManager:BroadcastCompletedAchievements(replyChannel, replyTarget)
        elseif peerAchRev > ourAchRev and GLF.Modules.AchievementManager then
            GLF.Modules.AchievementManager:RequestAchievementsFromPeer(sender)
        end

        -- 5. Guild Crafting Work Orders Sync
        local ourOrdersRev = gdb.syncState.ordersRev or 0
        local peerOrdersRev = tonumber(peerState.ordRev) or 0
        if ourOrdersRev > peerOrdersRev and GLF.Modules.WorkOrders then
            GLF.Modules.WorkOrders:BroadcastAllWorkOrders(replyChannel, replyTarget)
        elseif peerOrdersRev > ourOrdersRev and GLF.Modules.WorkOrders then
            GLF.Modules.WorkOrders:RequestWorkOrders(sender)
        end

        -- 6. Guild Rank Badges Customization Sync
        local ourBadgesRev = (gdb.settings and gdb.settings.rankBadgesRev) or 0
        local peerBadgesRev = tonumber(peerState.badgesRev) or 0
        if ourBadgesRev > peerBadgesRev then
            self:BroadcastRankBadges(replyChannel, replyTarget)
        end

        -- 7. Guild Professions Directory Sync
        local ourProfRev = gdb.syncState.professionsRev or 0
        local peerProfRev = tonumber(peerState.profRev) or 0
        if peerProfRev > ourProfRev and GLF.Modules.RecipeScanner then
            if GLF.Modules.RecipeScanner.RequestMissingOnlineGuildProfessions then
                GLF.Modules.RecipeScanner:RequestMissingOnlineGuildProfessions()
            end
        end

        -- 8. Guild RBAC Policy Sync (only push to GLF2 peers who are behind our rev)
        if GLF.PolicyManager and GLF.peerDualStack and GLF.peerDualStack[sender] then
            local ourPol = GLF.PolicyManager:GetPolicy()
            local ourPolRev = math.floor(tonumber(ourPol and ourPol.rev) or 0)
            local peerPolRev = select(1, GLF.PolicyManager:ParseStateTag(peerState.pol))
            if ourPolRev > peerPolRev then
                self:BroadcastPolicy(replyChannel, replyTarget)
            end
        end
    end)
end

function SyncEngine:BroadcastRankBadges(targetChannel, targetPlayer)
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.settings then return end
    local map = {}
    map["_rev"] = gdb.settings.rankBadgesRev or 1
    if gdb.settings.rankBadges then
        for rIdx, icon in pairs(gdb.settings.rankBadges) do
            map[tostring(rIdx)] = tostring(icon)
        end
    end
    local wire = self:EncodeMap(map)
    local channel = targetChannel or (targetPlayer and "WHISPER") or (IsInGuild() and "GUILD" or "WHISPER")
    self:QueueMessage("BADGES", wire, channel, targetPlayer, "BADGES:SYNC")
end

function SyncEngine:OnSyncRankBadges(data, sender)
    if not data then return end
    local gdb = GLF:GetGuildDB()
    if not gdb then return end
    gdb.settings = gdb.settings or {}
    gdb.settings.rankBadges = gdb.settings.rankBadges or {}
    local rev = tonumber(data._rev) or 0
    if rev <= (gdb.settings.rankBadgesRev or 0) and (gdb.settings.rankBadgesRev or 0) > 0 then
        return
    end
    gdb.settings.rankBadgesRev = rev
    for k, v in pairs(data) do
        if k ~= "_rev" then
            local rIdx = tonumber(k)
            if rIdx then
                gdb.settings.rankBadges[rIdx] = tostring(v)
            end
        end
    end
    GLF:RebuildChatBadgeCache()
    GLF:Emit("GLF_RANK_BADGES_UPDATED")
end

function SyncEngine:Init()
    self:RegisterDefaultHandlers()

    GLF.Compat.RegisterAddonMessagePrefix(PREFIX)
    if GLF.Compat.RegisterAddonMessagePrefix and PREFIX_V2 then
        pcall(function() GLF.Compat.RegisterAddonMessagePrefix(PREFIX_V2) end)
    end

    GLF:RegisterGameEvent("CHAT_MSG_ADDON", function(_, prefix, text, channel, sender)
        self:OnAddonMessage(prefix, text, channel, sender)
    end)

    GLF:RegisterGameEvent("PLAYER_REGEN_DISABLED", function()
        isInCombat = true
    end)

    GLF:RegisterGameEvent("GUILD_ROSTER_UPDATE", function()
        guildMemberSetDirty = true
    end)

    GLF:RegisterGameEvent("PLAYER_REGEN_ENABLED", function()
        isInCombat = false
    end)

    -- Outbound Token Bucket ticker (Ticks every 0.20s to replenish tokens and flush burst/paced frames)
    C_Timer.NewTicker(0.20, function()
        self:ProcessQueueTick()
    end)

    -- Inbound packet queue is event-driven via TriggerIncomingProcessing() on CHAT_MSG_ADDON (zero idle CPU)

    -- Dynamic Adaptive Gossip Heartbeat: scales ticker dynamically with online guild size
    -- (10 online = ~180-220s, 100 online = ~250-320s, 1000+ online = ~600-900s, collective guild addon traffic stays < 0.2 msg/s)
    local function ScheduleNextHeartbeat()
        local onlineCount = (GLF.GetOnlineGuildMembers and #GLF:GetOnlineGuildMembers()) or 1
        local baseInterval = math.min(900, math.max(GLF.Config.SYNC_INTERVAL_SECONDS or 180, onlineCount * 2.5))
        local jitterSpread = math.max(30, baseInterval * 0.25)
        local delay = baseInterval + (math.random() * jitterSpread)
        C_Timer.After(delay, function()
            if not isInCombat and IsInGuild() then
                self:BroadcastStateSummary("PERIODIC")
            end
            ScheduleNextHeartbeat()
        end)
    end
    ScheduleNextHeartbeat()
end
