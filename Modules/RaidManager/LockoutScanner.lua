-- ============================================================================
-- Guild Ledger: Forever - Modules/RaidManager/LockoutScanner.lua
-- Automatic Scanner for Saved Raid Instances, Onyxia Attunement (Drakefire Amulet),
-- Equipped Gear Durability %, Bag Raid Consumables & Active Raid Buffs
-- ============================================================================

local _, GLF = ...

local LockoutScanner = {}
GLF:RegisterModule("LockoutScanner", LockoutScanner)

local lastReadinessScanTime = 0
local cachedReadiness = nil
local cachedReadinessAt = 0

function LockoutScanner:CheckOnyxiaAttunement()
    local count = GLF.Compat.GetItemCount(16309, true)
    if count and count > 0 then
        return true
    end

    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
        if C_QuestLog.IsQuestFlaggedCompleted(6502) or C_QuestLog.IsQuestFlaggedCompleted(6602) then
            return true
        end
    end

    return false
end

-- Scans equipped gear durability (0-100%), bag raid consumables, and active player buffs
function LockoutScanner:ScanPlayerReadiness(forceBagScan)
    local now = GetTime()
    if not forceBagScan and cachedReadiness and (now - cachedReadinessAt) < 45 then
        return cachedReadiness
    end
    -- 1. Equipped Gear Durability %
    local curDur, maxDur = 0, 0
    if GetInventoryItemDurability then
        for slot = 1, 18 do
            local c, m = GetInventoryItemDurability(slot)
            if c and m and m > 0 then
                curDur = curDur + c
                maxDur = maxDur + m
            end
        end
    end
    local durabilityPct = (maxDur > 0) and math.floor((curDur / maxDur) * 100 + 0.5) or 100

    -- 2. Bag Consumables Scan (Bags 0 to 4)
    local healPots = 0
    local manaPots = 0
    local elixirs = 0
    local bandages = 0
    local foodAndOils = 0

    for bag = 0, 4 do
        local numSlots = 0
        if C_Container and C_Container.GetContainerNumSlots then
            numSlots = C_Container.GetContainerNumSlots(bag) or 0
        elseif GetContainerNumSlots then
            numSlots = GetContainerNumSlots(bag) or 0
        end

        for slot = 1, numSlots do
            local itemLink = nil
            local stackCount = 1

            if C_Container and C_Container.GetContainerItemInfo then
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if info then
                    itemLink = info.hyperlink
                    stackCount = info.stackCount or 1
                end
            elseif GetContainerItemInfo then
                local _, count, _, _, _, _, link = GetContainerItemInfo(bag, slot)
                itemLink = link
                stackCount = count or 1
            end

            if itemLink then
                local itemName, _, _, _, _, itemType, itemSubType = GLF.Compat.GetItemInfo(itemLink)
                if itemName then
                    local lowerName = string.lower(itemName)
                    local lowerSub = string.lower(itemSubType or "")
                    local lowerType = string.lower(itemType or "")

                    if string.find(lowerName, "healing potion", 1, true)
                        or string.find(lowerName, "healthstone", 1, true)
                        or string.find(lowerName, "whipper root", 1, true)
                        or string.find(lowerName, "rejuvenation potion", 1, true) then
                        healPots = healPots + stackCount
                    end

                    if string.find(lowerName, "mana potion", 1, true)
                        or string.find(lowerName, "night dragon", 1, true)
                        or string.find(lowerName, "rejuvenation potion", 1, true)
                        or string.find(lowerName, "demonic rune", 1, true)
                        or string.find(lowerName, "dark rune", 1, true) then
                        manaPots = manaPots + stackCount
                    end

                    if string.find(lowerName, "elixir", 1, true)
                        or string.find(lowerName, "flask", 1, true)
                        or string.find(lowerName, "protection potion", 1, true)
                        or string.find(lowerName, "free action", 1, true)
                        or string.find(lowerName, "limited invulnerability", 1, true)
                        or string.find(lowerName, "firewater", 1, true)
                        or string.find(lowerName, "juju", 1, true)
                        or string.find(lowerName, "zanza", 1, true) then
                        elixirs = elixirs + stackCount
                    end

                    if string.find(lowerName, "bandage", 1, true) or string.find(lowerSub, "bandage", 1, true) then
                        bandages = bandages + stackCount
                    end

                    if string.find(lowerName, "wizard oil", 1, true)
                        or string.find(lowerName, "mana oil", 1, true)
                        or string.find(lowerName, "sharpening stone", 1, true)
                        or string.find(lowerName, "weightstone", 1, true)
                        or string.find(lowerSub, "food", 1, true)
                        or (lowerType == "consumable" and (
                            string.find(lowerName, "cooked", 1, true)
                            or string.find(lowerName, "roast", 1, true)
                            or string.find(lowerName, "steak", 1, true)
                            or string.find(lowerName, "squid", 1, true)
                            or string.find(lowerName, "soup", 1, true)
                            or string.find(lowerName, "chops", 1, true)
                            or string.find(lowerName, "dumpling", 1, true)
                            or string.find(lowerName, "tuber", 1, true)
                        )) then
                        foodAndOils = foodAndOils + stackCount
                    end
                end
            end
        end
    end

    -- 3. Active Player Buffs Scan (Well Fed, Elixir/Flask, Raid Class Buffs)
    local hasFoodBuff = false
    local hasElixirBuff = false
    local raidBuffCount = 0

    for i = 1, 40 do
        local auraName = nil
        if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
            if ok and aura then
                auraName = aura.name
            end
        elseif UnitBuff then
            local ok, name = pcall(UnitBuff, "player", i)
            if ok then
                auraName = name
            end
        end

        if not auraName then break end
        local ln = string.lower(auraName)

        if string.find(ln, "well fed", 1, true)
            or string.find(ln, "blessed sunfruit", 1, true)
            or string.find(ln, "rumsey", 1, true) then
            hasFoodBuff = true
        end

        if string.find(ln, "elixir", 1, true)
            or string.find(ln, "flask", 1, true)
            or string.find(ln, "greater arcane", 1, true)
            or string.find(ln, "mongoose", 1, true)
            or string.find(ln, "giants", 1, true)
            or string.find(ln, "supreme power", 1, true)
            or string.find(ln, "distilled wisdom", 1, true)
            or string.find(ln, "titans", 1, true)
            or string.find(ln, "protection", 1, true) then
            hasElixirBuff = true
        end

        if string.find(ln, "fortitude", 1, true)
            or string.find(ln, "mark of the wild", 1, true)
            or string.find(ln, "gift of the wild", 1, true)
            or string.find(ln, "arcane intellect", 1, true)
            or string.find(ln, "arcane brilliance", 1, true)
            or string.find(ln, "blessing of", 1, true)
            or string.find(ln, "divine spirit", 1, true)
            or string.find(ln, "prayer of", 1, true) then
            raidBuffCount = raidBuffCount + 1
        end
    end

    local buffMask = (hasFoodBuff and 1 or 0) + (hasElixirBuff and 2 or 0) + ((raidBuffCount > 0) and 4 or 0)

    cachedReadiness = {
        durabilityPct = durabilityPct,
        healPots = healPots,
        manaPots = manaPots,
        elixirs = elixirs,
        bandages = bandages,
        foodCount = foodAndOils,
        buffMask = buffMask,
    }
    cachedReadinessAt = GetTime()
    return cachedReadiness
end

function LockoutScanner:ScanPlayerLockouts(isManualScan)
    if not isManualScan and InCombatLockdown and InCombatLockdown() then
        return
    end
    local gdb = GLF:GetGuildDB()
    local myName = GLF:GetPlayerShortName()
    local _, myClass = UnitClass("player")
    local myLevel = UnitLevel("player") or 60
    local now = GetServerTime()

    local attuned = self:CheckOnyxiaAttunement()
    local readiness = self:ScanPlayerReadiness(isManualScan)
    local instances = {}

    local numSaved = GetNumSavedInstances and GetNumSavedInstances() or 0
    for i = 1, numSaved do
        local name, id, reset, _, locked, extended, _, isRaid, maxPlayers, _, numEncounters, encounterProgress = GetSavedInstanceInfo(i)
        if name and (locked or extended) and (reset and reset > 0) then
            local matchedRaid = GLF:MatchRaidByName(name)
            local key = matchedRaid and matchedRaid.key or name
            instances[key] = {
                id = tonumber(id) or 0,
                progress = tonumber(encounterProgress) or 0,
                total = tonumber(numEncounters) or (matchedRaid and matchedRaid.bossCount or 1),
                resetAt = now + tonumber(reset),
                maxPlayers = tonumber(maxPlayers) or (matchedRaid and matchedRaid.size or 20),
            }
        end
    end

    gdb.raids.memberLockouts[myName] = {
        player = myName,
        level = myLevel,
        ilvl = GLF:GetPlayerEquippedItemLevel(),
        class = myClass or "WARRIOR",
        onyxiaAttuned = attuned,
        durabilityPct = readiness.durabilityPct,
        healPots = readiness.healPots,
        manaPots = readiness.manaPots,
        elixirs = readiness.elixirs,
        bandages = readiness.bandages,
        foodCount = readiness.foodCount,
        buffMask = readiness.buffMask,
        updatedAt = now,
        instances = instances,
    }

    -- Only broadcast across the network if explicitly requested (e.g. manual button click or readiness check).
    -- Passive gear swaps or zoning updates local DB silently to prevent network flood.
    if isManualScan then
        GLF.Database:TouchSyncState("RAIDS", myName)
        self:BroadcastMyLockout()
    end
    GLF:Emit("GLF_RAIDS_UPDATED")
end

function LockoutScanner:BroadcastMyLockout(channel, target)
    if not GLF.SyncEngine then return end
    local now = GetTime()
    self.lastLockoutBroadcastTime = self.lastLockoutBroadcastTime or 0

    -- Rate limit guild-wide broadcasts to at most once every 3 minutes
    if not target and (now - self.lastLockoutBroadcastTime) < 180 then
        return
    end
    if not target then
        self.lastLockoutBroadcastTime = now
    end

    local gdb = GLF:GetGuildDB()
    local myName = GLF:GetPlayerShortName()
    local rec = gdb.raids.memberLockouts[myName]
    if not rec then return end

    local bd = rec.instances["BARROW_DEEPS"]
    local hs = rec.instances["HYJAL_SUMMIT"]
    local ony = rec.instances["ONYXIAS_LAIR"]

    local payload = GLF.SyncEngine:EncodeMap({
        player = myName,
        level = rec.level,
        ilvl = rec.ilvl or GLF:GetPlayerEquippedItemLevel(),
        class = rec.class,
        attuned = rec.onyxiaAttuned and true or false,
        dur = rec.durabilityPct or 100,
        hp = rec.healPots or 0,
        mp = rec.manaPots or 0,
        elx = rec.elixirs or 0,
        bnd = rec.bandages or 0,
        fd = rec.foodCount or 0,
        bf = rec.buffMask or 0,
        updatedAt = rec.updatedAt,
        bd_id = bd and bd.id or 0,
        bd_prog = bd and bd.progress or 0,
        bd_rst = bd and bd.resetAt or 0,
        hs_id = hs and hs.id or 0,
        hs_prog = hs and hs.progress or 0,
        hs_rst = hs and hs.resetAt or 0,
        ony_id = ony and ony.id or 0,
        ony_prog = ony and ony.progress or 0,
        ony_rst = ony and ony.resetAt or 0,
    })
    GLF.SyncEngine:QueueMessage("LOCKOUT", payload, channel, target, "LOCKOUT:" .. myName)
end

-- Broadcasts a guild-wide readiness & consumable check request
function LockoutScanner:RequestGuildReadinessCheck()
    if not IsInGuild() or not GLF.SyncEngine then return end
    self:ScanPlayerLockouts(true)
    local payload = GLF.SyncEngine:EncodeMap({
        reqBy = GLF:GetPlayerShortName(),
        ts = GetServerTime(),
    })
    GLF.SyncEngine:QueueMessage("READY_REQ", payload, "GUILD", nil, "READY_REQ")
end

function LockoutScanner:OnSyncReadinessRequest(data, channel, sender)
    -- Normalize arguments whether called as (data, sender) or (data, channel, sender)
    if not sender and channel and channel ~= "GUILD" and channel ~= "OFFICER" and channel ~= "PARTY" and channel ~= "RAID" then
        sender = channel
        channel = "GUILD"
    end
    if (not sender or sender == "GUILD" or sender == "OFFICER" or sender == "PARTY" or sender == "RAID") and data and data.reqBy then
        sender = data.reqBy
    end
    if not sender or sender == "" then return end

    local myName = GLF:GetPlayerShortName()
    if GLF:IsSamePlayer(sender, myName) then return end
    if (GetTime() - lastReadinessScanTime) < 10 then return end
    lastReadinessScanTime = GetTime()

    -- Reply with jitter directly to the requester via WHISPER (does not flood the entire guild)
    local delay = 0.8 + math.random() * 2.5
    C_Timer.After(delay, function()
        self:ScanPlayerLockouts(false)
        self:BroadcastMyLockout("WHISPER", GLF:ShortName(sender))
    end)
end

function LockoutScanner:OnSyncLockout(data, sender)
    if not data or not data.player then return end
    local gdb = GLF:GetGuildDB()
    local p = data.player
    local now = GetServerTime()

    local instances = {}
    if (tonumber(data.bd_id) or 0) > 0 and (tonumber(data.bd_rst) or 0) > now then
        instances["BARROW_DEEPS"] = { id = tonumber(data.bd_id), progress = tonumber(data.bd_prog) or 0, total = 8, resetAt = tonumber(data.bd_rst) }
    end
    if (tonumber(data.hs_id) or 0) > 0 and (tonumber(data.hs_rst) or 0) > now then
        instances["HYJAL_SUMMIT"] = { id = tonumber(data.hs_id), progress = tonumber(data.hs_prog) or 0, total = 13, resetAt = tonumber(data.hs_rst) }
    end
    if (tonumber(data.ony_id) or 0) > 0 and (tonumber(data.ony_rst) or 0) > now then
        instances["ONYXIAS_LAIR"] = { id = tonumber(data.ony_id), progress = tonumber(data.ony_prog) or 0, total = 1, resetAt = tonumber(data.ony_rst) }
    end

    gdb.raids.memberLockouts[p] = {
        player = p,
        level = tonumber(data.level) or 60,
        ilvl = tonumber(data.ilvl) or 0,
        class = data.class or "WARRIOR",
        onyxiaAttuned = data.attuned and true or false,
        durabilityPct = tonumber(data.dur) or 100,
        healPots = tonumber(data.hp) or 0,
        manaPots = tonumber(data.mp) or 0,
        elixirs = tonumber(data.elx) or 0,
        bandages = tonumber(data.bnd) or 0,
        foodCount = tonumber(data.fd) or 0,
        buffMask = tonumber(data.bf) or 0,
        updatedAt = tonumber(data.updatedAt) or now,
        instances = instances,
    }
    GLF.Database:TouchSyncState("RAIDS", sender)
    GLF:Emit("GLF_RAIDS_UPDATED")
end

-- Returns the full Raid Eligibility, Lockout & Readiness Matrix for guild members
function LockoutScanner:GetEligibilityMatrix()
    local gdb = GLF:GetGuildDB()
    local now = GetServerTime()
    local rosterMap = GLF:GetAllGuildRosterMap()
    local rows = {}

    local seen = {}
    for playerName, lockRec in pairs(gdb.raids.memberLockouts) do
        local r = rosterMap[playerName] or rosterMap[GLF:ShortName(playerName)]
        local displayPlayerName = (r and r.name) or GLF:ShortName(playerName)
        if not seen[displayPlayerName] then
            seen[displayPlayerName] = true
            if lockRec.instances then
                for k, inst in pairs(lockRec.instances) do
                    if (inst.resetAt or 0) <= now then
                        lockRec.instances[k] = nil
                    end
                end
            end
            table.insert(rows, {
                player = displayPlayerName,
                class = lockRec.class or (r and r.class) or "WARRIOR",
                level = lockRec.level or (r and r.level) or 60,
                ilvl = tonumber(lockRec.ilvl) or 0,
                online = r and r.online or (displayPlayerName == GLF:GetPlayerShortName()),
                onyxiaAttuned = lockRec.onyxiaAttuned,
                durabilityPct = tonumber(lockRec.durabilityPct) or 100,
                healPots = tonumber(lockRec.healPots) or 0,
                manaPots = tonumber(lockRec.manaPots) or 0,
                elixirs = tonumber(lockRec.elixirs) or 0,
                bandages = tonumber(lockRec.bandages) or 0,
                foodCount = tonumber(lockRec.foodCount) or 0,
                buffMask = tonumber(lockRec.buffMask) or 0,
                hasScannedReadiness = (lockRec.updatedAt or 0) > 0,
                instances = lockRec.instances or {},
                updatedAt = lockRec.updatedAt or 0,
            })
        end
    end

    -- Include online guild members even before they scan so the matrix is populated
    for _, r in pairs(rosterMap) do
        local fullName = r.name
        if fullName and not seen[fullName] and (r.online or (r.level or 1) >= 55) then
            seen[fullName] = true
            table.insert(rows, {
                player = fullName,
                class = r.class,
                level = r.level,
                ilvl = 0,
                online = r.online,
                onyxiaAttuned = false,
                durabilityPct = 100,
                healPots = 0,
                manaPots = 0,
                elixirs = 0,
                bandages = 0,
                foodCount = 0,
                buffMask = 0,
                hasScannedReadiness = false,
                instances = {},
                updatedAt = 0,
            })
        end
    end

    table.sort(rows, function(a, b)
        if a.online ~= b.online then return a.online end
        if (a.ilvl or 0) ~= (b.ilvl or 0) then return (a.ilvl or 0) > (b.ilvl or 0) end
        if (a.level or 1) ~= (b.level or 1) then return (a.level or 1) > (b.level or 1) end
        return a.player < b.player
    end)
    return rows
end

function LockoutScanner:Init()
    GLF:RegisterGameEvent("PLAYER_ENTERING_WORLD", function()
        if RequestRaidInfo then pcall(RequestRaidInfo) end
        C_Timer.After(5, function() self:ScanPlayerLockouts(false) end)
    end)

    GLF:RegisterGameEvent("PLAYER_EQUIPMENT_CHANGED", function()
        if self.pendingEquipScan then return end
        self.pendingEquipScan = true
        C_Timer.After(3.0, function()
            self.pendingEquipScan = false
            self:ScanPlayerLockouts(false)
        end)
    end)

    GLF:RegisterGameEvent("UPDATE_INSTANCE_INFO", function()
        self:ScanPlayerLockouts(false)
    end)

    GLF:RegisterGameEvent("BOSS_KILL", function()
        if RequestRaidInfo then pcall(RequestRaidInfo) end
    end)
end
