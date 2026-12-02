-- ============================================================================
-- Guild Ledger: Forever - Modules/Analytics/GuildAnalytics.lua
-- Comprehensive Guild Analytics, Demographics, Distributed Activity Tracker
-- Features:
--   - 24-bit UTC hourly presence bitmasking (Zero-flood P2P sync via bit.bor)
--   - 14-day Rolling Window TTL cleanup (Constrained SavedVariables size)
--   - Jittered single-responder suppression for network stability
--   - Multi-dimensional demographics (Rank filters, Mains-only, Pre-Raid 55-59)
--   - Weekday vs Weekend 24h Prime Time curve
--   - Drama-preventing Roster Audit (Main-protection for inactive alts)
--   - 14-day Unique Player Addon Adoption KPI & Version tracker
-- ============================================================================

local ADDON_NAME, GLF = ...

local GuildAnalytics = {
    initialized = false,
    lastSampleTime = 0,
    pendingSyncReqs = {},
    pendingResponses = {},
    cache = {
        kpi = nil,
        kpiTime = 0,
        demo = {},
        demoTime = {},
        activity = {},
        activityTime = {},
        month = {},
        monthTime = {},
        identityMap = {},
        identityMapTime = 0,
    },
}

GLF.Modules = GLF.Modules or {}
GLF.Modules.GuildAnalytics = GuildAnalytics

function GuildAnalytics:InvalidateCache()
    self.cache.kpi = nil
    self.cache.kpiTime = 0
    self.cache.demo = {}
    self.cache.demoTime = {}
    self.cache.activity = {}
    self.cache.activityTime = {}
    self.cache.month = {}
    self.cache.monthTime = {}
    self.cache.identityMap = {}
    self.cache.identityMapTime = 0
end

-- ============================================================================
-- Local Client Date & Hour Helpers (Accurate midnight-rollover tracking)
-- ============================================================================
local function GetCurrentUTCDateStr()
    return date("%Y-%m-%d")
end

local function GetCurrentUTCHour()
    local t = date("*t")
    return t.hour -- 0 to 23 (client local hour aligned with calendar)
end

local function ParseDateKey(dateStr)
    if not dateStr then return nil end
    local y, m, d = string.match(dateStr, "^(%d+)-(%d+)-(%d+)$")
    if y and m and d then
        return tonumber(y), tonumber(m), tonumber(d)
    end
    return nil
end

local function GetDateEpoch(dateStr)
    local y, m, d = ParseDateKey(dateStr)
    if not y then return 0 end
    return time({ year = y, month = m, day = d, hour = 12, min = 0, sec = 0 })
end

-- Cached Single-Pass Roster Identity Resolver (Drastically avoids duplicate 400+ member note parsing)
function GuildAnalytics:GetCachedGuildIdentities()
    local now = GetTime()
    if self.cache.identityMapTime and (now - self.cache.identityMapTime < 45) and next(self.cache.identityMap) then
        return self.cache.identityMap
    end

    local map = {}
    local numMembers = GetNumGuildMembers()
    for i = 1, numMembers do
        local name, rankName, rankIndex, _, _, _, publicNote, officerNote, online = GetGuildRosterInfo(i)
        if name then
            local cleanFullName = (GLF.CanonicalMemberName and GLF:CanonicalMemberName(name)) or name
            local identity = GLF.ResolveGuildCharacterIdentity and GLF:ResolveGuildCharacterIdentity(name, rankName, rankIndex, publicNote, officerNote)
            map[name] = {
                fullName = cleanFullName,
                rankName = rankName,
                rankIndex = rankIndex,
                publicNote = publicNote,
                officerNote = officerNote,
                online = online,
                identity = identity,
            }
        end
    end

    self.cache.identityMap = map
    self.cache.identityMapTime = now
    return map
end

-- Simple deterministic 16-bit hash for day data
local function ComputeDayHash(dayTable)
    if not dayTable then return "0000" end
    local hash = 0
    for name, mask in pairs(dayTable) do
        local nVal = 0
        for i = 1, #name do
            nVal = (nVal * 31 + string.byte(name, i)) % 65535
        end
        hash = (hash + nVal + (mask or 0)) % 65535
    end
    return string.format("%04X", hash)
end

-- ============================================================================
-- Storage & 14-day Rolling TTL Cleanup
-- ============================================================================
function GuildAnalytics:EnsureDB()
    local gdb = GLF:GetGuildDB()
    if not gdb then return nil end
    gdb.analytics = gdb.analytics or {}
    gdb.analytics.days = gdb.analytics.days or {}
    return gdb.analytics
end

function GuildAnalytics:PruneOldDays()
    local adb = self:EnsureDB()
    if not adb or not adb.days then return end

    local nowEpoch = time()
    local cutoff = nowEpoch - (90 * 86400) -- 90 days retention (3 months of calendar history)

    for dayKey, _ in pairs(adb.days) do
        local epoch = GetDateEpoch(dayKey)
        if epoch > 0 and epoch < cutoff then
            adb.days[dayKey] = nil
        end
    end
end

-- ============================================================================
-- Local Online Roster Sampling (Zero-flood local collection)
-- ============================================================================
function GuildAnalytics:SampleOnlineRoster(force)
    if not IsInGuild() then return end
    local now = GetTime()
    if not force and (now - self.lastSampleTime < 300) then
        return -- Sample at most once every 5 minutes
    end
    self.lastSampleTime = now

    local adb = self:EnsureDB()
    if not adb then return end

    local todayKey = GetCurrentUTCDateStr()
    local curHour = GetCurrentUTCHour()
    local hourBit = bit.lshift(1, curHour)

    adb.days[todayKey] = adb.days[todayKey] or {}
    local dayData = adb.days[todayKey]

    local numMembers = GetNumGuildMembers()
    for i = 1, numMembers do
        local name, _, _, _, _, _, _, _, online = GetGuildRosterInfo(i)
        if online and name then
            local short = GLF:ShortName(name)
            if short and short ~= "" then
                dayData[short] = bit.bor(dayData[short] or 0, hourBit)
            end
        end
    end
    self:InvalidateCache()
end

-- ============================================================================
-- P2P Zero-Flood Gossip Sync Protocol (Single-Responder Suppression)
-- ============================================================================
function GuildAnalytics:BroadcastHello()
    if not IsInGuild() or not GLF.SyncEngine then return end
    local adb = self:EnsureDB()
    if not adb then return end

    -- Gather last 7 days and their checksums
    local nowEpoch = time()
    local items = {}

    for i = 0, 6 do
        local dt = date("!*t", nowEpoch - (i * 86400))
        local dKey = string.format("%04d-%02d-%02d", dt.year, dt.month, dt.day)
        local hash = ComputeDayHash(adb.days[dKey])
        table.insert(items, dKey .. ":" .. hash)
    end

    local payload = table.concat(items, ",")
    if GLF.SyncEngine and GLF.SyncEngine.QueueMessage then
        GLF.SyncEngine:QueueMessage("AN_HELLO", payload, "GUILD")
    end
end

function GuildAnalytics:OnSyncHello(payload, sender)
    if not payload or sender == GLF:GetPlayerShortName() then return end
    local adb = self:EnsureDB()
    if not adb then return end

    for entry in string.gmatch(payload, "([^,]+)") do
        local dKey, peerHash = string.match(entry, "^([^:]+):([^:]+)$")
        if dKey and peerHash then
            local localHash = ComputeDayHash(adb.days[dKey])
            if localHash ~= peerHash then
                -- Request day update from the peer
                if not self.pendingSyncReqs[dKey] or (GetTime() - self.pendingSyncReqs[dKey] > 30) then
                    self.pendingSyncReqs[dKey] = GetTime()
                    if GLF.SyncEngine and GLF.SyncEngine.QueueMessage then
                        GLF.SyncEngine:QueueMessage("AN_REQ", dKey, "GUILD")
                    end
                end
            end
        end
    end
end

function GuildAnalytics:OnSyncReq(dKey, sender)
    if not dKey or not sender or sender == GLF:GetPlayerShortName() then return end
    local adb = self:EnsureDB()
    if not adb or not adb.days or not adb.days[dKey] then return end

    -- Cancel any existing pending response for this day
    if self.pendingResponses[dKey] then
        self.pendingResponses[dKey]:Cancel()
        self.pendingResponses[dKey] = nil
    end

    -- Jitter formula: 2.0 + math.random() * 3.5 seconds
    local jitter = 2.0 + (math.random() * 3.5)
    self.pendingResponses[dKey] = C_Timer.NewTimer(jitter, function()
        self.pendingResponses[dKey] = nil
        self:SendDayData(dKey)
    end)
end

function GuildAnalytics:SendDayData(dKey)
    local adb = self:EnsureDB()
    if not adb or not adb.days or not adb.days[dKey] then return end

    local pairsList = {}
    for name, mask in pairs(adb.days[dKey]) do
        if mask and mask > 0 then
            table.insert(pairsList, name .. ":" .. string.format("%X", mask))
        end
    end

    if #pairsList == 0 then return end

    -- Chunk packets under 200 bytes
    local currentChunk = {}
    local currentLen = #dKey + 1

    for _, pair in ipairs(pairsList) do
        local pLen = #pair + 1
        if currentLen + pLen > 190 then
            local chunkStr = dKey .. "#" .. table.concat(currentChunk, ",")
            if GLF.SyncEngine and GLF.SyncEngine.QueueMessage then
                GLF.SyncEngine:QueueMessage("AN_DATA", chunkStr, "GUILD")
            end
            currentChunk = { pair }
            currentLen = #dKey + 1 + pLen
        else
            table.insert(currentChunk, pair)
            currentLen = currentLen + pLen
        end
    end

    if #currentChunk > 0 then
        local chunkStr = dKey .. "#" .. table.concat(currentChunk, ",")
        if GLF.SyncEngine and GLF.SyncEngine.QueueMessage then
            GLF.SyncEngine:QueueMessage("AN_DATA", chunkStr, "GUILD")
        end
    end
end

function GuildAnalytics:OnSyncData(payload, sender)
    if not payload then return end
    local dKey, dataStr = string.match(payload, "^([^#]+)#(.+)$")
    if not dKey or not dataStr then return end

    -- Suppression Rule: If we had a pending response for this dayKey, cancel it!
    -- Another peer already fulfilled the request, preventing channel flood.
    if self.pendingResponses[dKey] then
        self.pendingResponses[dKey]:Cancel()
        self.pendingResponses[dKey] = nil
    end

    if sender == GLF:GetPlayerShortName() then return end

    local adb = self:EnsureDB()
    if not adb then return end

    adb.days[dKey] = adb.days[dKey] or {}
    local dayData = adb.days[dKey]

    for item in string.gmatch(dataStr, "([^,]+)") do
        local name, hexMask = string.match(item, "^([^:]+):([0-9A-Fa-f]+)$")
        if name and hexMask then
            local maskVal = tonumber(hexMask, 16) or 0
            if maskVal > 0 then
                dayData[name] = bit.bor(dayData[name] or 0, maskVal)
            end
        end
    end
    self:InvalidateCache()
end

-- ============================================================================
-- Demographic Calculations (Rank Filtering, Mains-Only, Level 55-59 Pre-Raid)
-- ============================================================================
function GuildAnalytics:GetDemographics(filterOptions)
    filterOptions = filterOptions or {}
    local excludedRanks = filterOptions.excludedRanks or {}
    local mainsOnly = filterOptions.mainsOnly or false
    local maxLevelOnly = filterOptions.maxLevelOnly or false
    local onlineOnly = filterOptions.onlineOnly or false

    -- Fast-path cache lookup (avoids re-scanning 400+ members on rapid tab clicks)
    local fKey = string.format("%s_%s_%s", mainsOnly and "M" or "A", maxLevelOnly and "60" or "ALL", onlineOnly and "ON" or "OFF")
    for rIdx in pairs(excludedRanks) do
        fKey = fKey .. "_" .. rIdx
    end
    local now = GetTime()
    if self.cache.demoTime[fKey] and (now - (self.cache.demoTime[fKey] or 0) < 30) and self.cache.demo[fKey] then
        return self.cache.demo[fKey]
    end

    local identities = self:GetCachedGuildIdentities()

    local classes = {
        WARRIOR = 0, PALADIN = 0, HUNTER = 0, ROGUE = 0, PRIEST = 0,
        SHAMAN = 0, MAGE = 0, WARLOCK = 0, DRUID = 0,
    }

    local races = {
        Human = 0, Dwarf = 0, NightElf = 0, Gnome = 0,
        Orc = 0, Undead = 0, Tauren = 0, Troll = 0,
    }

    local levelBrackets = {
        b1_19   = 0,
        b20_29  = 0,
        b30_39  = 0,
        b40_49  = 0,
        b50_54  = 0,
        b55_59  = 0, -- Pre-Raid callout
        b60     = 0, -- Max level
    }

    local classDetails = {}
    for cName in pairs(classes) do
        classDetails[cName] = {
            class = cName,
            count = 0,
            onlineCount = 0,
            mainsCount = 0,
            altsCount = 0,
            levels = {},
            levelSum = 0,
            avgLevel = 0,
            medianLevel = 0,
            minLevel = 60,
            maxLevel = 1,
            pct = 0,
            levelBrackets = {
                b1_19   = 0,
                b20_29  = 0,
                b30_39  = 0,
                b40_49  = 0,
                b50_54  = 0,
                b55_59  = 0,
                b60     = 0,
            },
            onlineBrackets = {
                b1_19   = 0,
                b20_29  = 0,
                b30_39  = 0,
                b40_49  = 0,
                b50_54  = 0,
                b55_59  = 0,
                b60     = 0,
            },
            onlineMembers = {},
        }
    end

    local bracketClassBreakdown = {
        b60     = { total = 0, online = 0, classes = {} },
        b55_59  = { total = 0, online = 0, classes = {} },
        b50_54  = { total = 0, online = 0, classes = {} },
        b40_49  = { total = 0, online = 0, classes = {} },
        b30_39  = { total = 0, online = 0, classes = {} },
        b20_29  = { total = 0, online = 0, classes = {} },
        b1_19   = { total = 0, online = 0, classes = {} },
    }
    for _, bData in pairs(bracketClassBreakdown) do
        for cName in pairs(classes) do
            bData.classes[cName] = { count = 0, onlineCount = 0 }
        end
    end

    local roles = {
        tank   = 0,
        healer = 0,
        melee  = 0,
        ranged = 0,
    }

    local totalFiltered = 0
    local levelSum = 0
    local allLevels = {}
    local numMembers = GetNumGuildMembers()

    for i = 1, numMembers do
        local name, rankName, rankIndex, level, _, zone, publicNote, officerNote, online, _, classFileName = GetGuildRosterInfo(i)
        if name and classFileName then
            local short = GLF:ShortName(name)
            local pass = true

            -- Rank filter
            if excludedRanks[rankIndex] then
                pass = false
            end

            -- Max Level filter
            if pass and maxLevelOnly and (level or 1) < 60 then
                pass = false
            end

            -- Online filter
            if pass and onlineOnly and not online then
                pass = false
            end

            local identity = identities[name] and identities[name].identity

            -- Mains-Only filter
            if pass and mainsOnly then
                if identity and identity.isAlt then
                    pass = false
                end
            end

            if pass then
                totalFiltered = totalFiltered + 1
                local lvl = level or 1
                levelSum = levelSum + lvl
                table.insert(allLevels, lvl)

                -- Class
                if classes[classFileName] ~= nil then
                    classes[classFileName] = classes[classFileName] + 1
                end

                -- Detailed Class Stats (for rich sorting, median, and drill-down)
                local cd = classDetails[classFileName]
                if cd then
                    cd.count = cd.count + 1
                    cd.levelSum = cd.levelSum + lvl
                    table.insert(cd.levels, lvl)
                    if lvl < cd.minLevel then cd.minLevel = lvl end
                    if lvl > cd.maxLevel then cd.maxLevel = lvl end

                    if identity and identity.isAlt then
                        cd.altsCount = cd.altsCount + 1
                    else
                        cd.mainsCount = cd.mainsCount + 1
                    end

                    if online then
                        cd.onlineCount = cd.onlineCount + 1
                        if #cd.onlineMembers < 8 then
                            table.insert(cd.onlineMembers, { name = name, level = lvl })
                        end
                    end

                    if lvl >= 60 then
                        cd.levelBrackets.b60 = cd.levelBrackets.b60 + 1
                    elseif lvl >= 55 then
                        cd.levelBrackets.b55_59 = cd.levelBrackets.b55_59 + 1
                    elseif lvl >= 50 then
                        cd.levelBrackets.b50_54 = cd.levelBrackets.b50_54 + 1
                    elseif lvl >= 40 then
                        cd.levelBrackets.b40_49 = cd.levelBrackets.b40_49 + 1
                    elseif lvl >= 30 then
                        cd.levelBrackets.b30_39 = cd.levelBrackets.b30_39 + 1
                    elseif lvl >= 20 then
                        cd.levelBrackets.b20_29 = cd.levelBrackets.b20_29 + 1
                    else
                        cd.levelBrackets.b1_19 = cd.levelBrackets.b1_19 + 1
                    end

                    -- Bracket key computation for bidirectional bracket breakdown
                    local bKey = "b1_19"
                    if lvl >= 60 then
                        bKey = "b60"
                    elseif lvl >= 55 then
                        bKey = "b55_59"
                    elseif lvl >= 50 then
                        bKey = "b50_54"
                    elseif lvl >= 40 then
                        bKey = "b40_49"
                    elseif lvl >= 30 then
                        bKey = "b30_39"
                    elseif lvl >= 20 then
                        bKey = "b20_29"
                    end

                    if bracketClassBreakdown[bKey] then
                        local bEntry = bracketClassBreakdown[bKey]
                        bEntry.total = bEntry.total + 1
                        if bEntry.classes[classFileName] then
                            bEntry.classes[classFileName].count = bEntry.classes[classFileName].count + 1
                        end
                        if online then
                            bEntry.online = bEntry.online + 1
                            if bEntry.classes[classFileName] then
                                bEntry.classes[classFileName].onlineCount = bEntry.classes[classFileName].onlineCount + 1
                            end
                            cd.onlineBrackets[bKey] = cd.onlineBrackets[bKey] + 1
                        end
                    end
                end

                -- Roles estimation
                if classFileName == "WARRIOR" then
                    roles.tank = roles.tank + 1
                    roles.melee = roles.melee + 1
                elseif classFileName == "PALADIN" then
                    roles.healer = roles.healer + 1
                    roles.melee = roles.melee + 1
                elseif classFileName == "PRIEST" then
                    roles.healer = roles.healer + 1
                    roles.ranged = roles.ranged + 1
                elseif classFileName == "SHAMAN" then
                    roles.healer = roles.healer + 1
                    roles.ranged = roles.ranged + 1
                elseif classFileName == "DRUID" then
                    roles.healer = roles.healer + 1
                    roles.tank = roles.tank + 1
                elseif classFileName == "ROGUE" then
                    roles.melee = roles.melee + 1
                elseif classFileName == "HUNTER" or classFileName == "MAGE" or classFileName == "WARLOCK" then
                    roles.ranged = roles.ranged + 1
                end

                -- Overall Level Brackets
                if lvl >= 60 then
                    levelBrackets.b60 = levelBrackets.b60 + 1
                elseif lvl >= 55 then
                    levelBrackets.b55_59 = levelBrackets.b55_59 + 1
                elseif lvl >= 50 then
                    levelBrackets.b50_54 = levelBrackets.b50_54 + 1
                elseif lvl >= 40 then
                    levelBrackets.b40_49 = levelBrackets.b40_49 + 1
                elseif lvl >= 30 then
                    levelBrackets.b30_39 = levelBrackets.b30_39 + 1
                elseif lvl >= 20 then
                    levelBrackets.b20_29 = levelBrackets.b20_29 + 1
                else
                    levelBrackets.b1_19 = levelBrackets.b1_19 + 1
                end
            end
        end
    end

    local avgLevel = totalFiltered > 0 and (levelSum / totalFiltered) or 0
    table.sort(allLevels)
    local medianLevel = #allLevels > 0 and allLevels[math.ceil(#allLevels / 2)] or 0

    for _, cd in pairs(classDetails) do
        if cd.count > 0 then
            table.sort(cd.levels)
            cd.avgLevel = cd.levelSum / cd.count
            cd.medianLevel = cd.levels[math.ceil(#cd.levels / 2)] or 0
            cd.pct = totalFiltered > 0 and math.floor((cd.count / totalFiltered) * 100) or 0
        else
            cd.minLevel = 0
            cd.maxLevel = 0
            cd.avgLevel = 0
            cd.medianLevel = 0
            cd.pct = 0
        end
    end

    local res = {
        total = totalFiltered,
        avgLevel = avgLevel,
        medianLevel = medianLevel,
        classes = classes,
        classDetails = classDetails,
        levelBrackets = levelBrackets,
        bracketClassBreakdown = bracketClassBreakdown,
        roles = roles,
    }
    self.cache.demo[fKey] = res
    self.cache.demoTime[fKey] = now
    return res
end

-- ============================================================================
-- 24-Hour Activity & Prime Time Analysis (Weekday vs. Weekend Splitting)
-- ============================================================================
function GuildAnalytics:GetActivityAnalytics(mode)
    mode = mode or "ALL" -- "ALL", "WEEKDAY", "WEEKEND"
    local now = GetTime()
    if self.cache.activityTime[mode] and (now - self.cache.activityTime[mode] < 45) and self.cache.activity[mode] then
        return self.cache.activity[mode]
    end

    local adb = self:EnsureDB()
    if not adb or not adb.days then
        return { hourly = {}, peakHour = 20, peakCount = 0, totalObserved = 0, daysSampled = 0 }
    end

    local hourlyCounts = {}
    for h = 0, 23 do hourlyCounts[h] = 0 end

    local daysSampled = 0
    local nowEpoch = time()

    for i = 0, 13 do
        local checkEpoch = nowEpoch - (i * 86400)
        local dt = date("*t", checkEpoch)
        local dKey = string.format("%04d-%02d-%02d", dt.year, dt.month, dt.day)

        local isWeekend = (dt.wday == 1 or dt.wday == 7) -- 1=Sun, 7=Sat
        local include = false
        if mode == "ALL" then
            include = true
        elseif mode == "WEEKDAY" and not isWeekend then
            include = true
        elseif mode == "WEEKEND" and isWeekend then
            include = true
        end

        if include then
            local dayAct = self:GetDayActivity(dKey)
            if dayAct and dayAct.totalUnique > 0 then
                daysSampled = daysSampled + 1
                for h = 0, 23 do
                    hourlyCounts[h] = hourlyCounts[h] + (dayAct.hourly[h] or 0)
                end
            end
        end
    end

    local divisor = math.max(1, daysSampled)
    local normalizedHourly = {}
    local peakHour = 20
    local peakCount = 0

    for h = 0, 23 do
        local avg = math.floor((hourlyCounts[h] / divisor) + 0.5)
        normalizedHourly[h] = avg
        if avg > peakCount then
            peakCount = avg
            peakHour = h
        end
    end

    local res = {
        hourly = normalizedHourly,
        peakHour = peakHour,
        peakCount = peakCount,
        daysSampled = daysSampled,
    }
    self.cache.activity[mode] = res
    self.cache.activityTime[mode] = now
    return res
end

-- ============================================================================
-- Calendar Day Activity & Month Breakdown (Historical 90-Day Analysis)
-- Fast single-pass calculation with zero redundant GC allocations
-- ============================================================================
function GuildAnalytics:GetDayActivity(dKey, sharedCharToMain)
    local adb = self:EnsureDB()
    if not adb or not adb.days then
        return nil
    end

    local curTable = adb.days[dKey]

    -- Backward compatibility fallback for older records that may have logged midnight under previous date
    local prevTable = nil
    local y, m, d = ParseDateKey(dKey)
    if y then
        local epoch = GetDateEpoch(dKey)
        local prevKey = date("%Y-%m-%d", epoch - 86400)
        prevTable = adb.days[prevKey]
    end

    if not curTable and not prevTable then
        return nil
    end

    local charToMain = sharedCharToMain or {}
    local function GetMainFast(charName)
        local m = charToMain[charName]
        if not m then
            m = charName
            if GLF.GetMainForCharacter then
                local resolved = GLF:GetMainForCharacter(charName, false)
                if resolved and resolved ~= "" and not GLF:IsSamePlayer(resolved, charName) then
                    m = resolved
                end
            end
            charToMain[charName] = m
        end
        return m
    end

    local hourlyCounts = {}
    for h = 0, 23 do hourlyCounts[h] = 0 end

    local uniquePlayers = {}
    local totalFound = 0

    -- 1. Process current day's recorded activity (Hours 0..23)
    if curTable then
        for charName, mask in pairs(curTable) do
            if mask and mask > 0 then
                local mainName = GetMainFast(charName)
                if not uniquePlayers[mainName] then
                    uniquePlayers[mainName] = true
                    totalFound = totalFound + 1
                end

                for h = 0, 23 do
                    if bit.band(mask, bit.lshift(1, h)) ~= 0 then
                        hourlyCounts[h] = hourlyCounts[h] + 1
                    end
                end
            end
        end
    end

    -- 2. Backward compatibility fallback: If hour 0 in curTable had 0 activity, check hour 23 of previous UTC day
    if prevTable and hourlyCounts[0] == 0 then
        local bit23 = bit.lshift(1, 23)
        for charName, mask in pairs(prevTable) do
            if mask and mask > 0 and bit.band(mask, bit23) ~= 0 then
                local mainName = GetMainFast(charName)
                hourlyCounts[0] = hourlyCounts[0] + 1
                if not uniquePlayers[mainName] then
                    uniquePlayers[mainName] = true
                    totalFound = totalFound + 1
                end
            end
        end
    end

    if totalFound == 0 then
        return nil
    end

    local peakHour = 20
    local peakCount = 0
    for h = 0, 23 do
        if hourlyCounts[h] > peakCount then
            peakCount = hourlyCounts[h]
            peakHour = h
        end
    end

    return {
        dKey = dKey,
        totalUnique = totalFound,
        hourly = hourlyCounts,
        peakHour = peakHour,
        peakCount = peakCount,
    }
end

function GuildAnalytics:GetMonthActivity(year, month)
    local now = GetTime()
    local ymKey = string.format("%04d-%02d", year, month)
    if self.cache.monthTime[ymKey] and (now - self.cache.monthTime[ymKey] < 60) and self.cache.month[ymKey] then
        return self.cache.month[ymKey]
    end

    local adb = self:EnsureDB()
    local res = {
        year = year,
        month = month,
        days = {},
        monthMax = 0,
        totalDays = 0,
        sumUnique = 0,
    }
    if not adb or not adb.days then return res end

    local daysInMonth = 31
    if month == 4 or month == 6 or month == 9 or month == 11 then
        daysInMonth = 30
    elseif month == 2 then
        local isLeap = (year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0))
        daysInMonth = isLeap and 29 or 28
    end

    -- Single shared identity cache across the entire month (ultra-fast single pass!)
    local sharedCharToMain = {}

    for d = 1, daysInMonth do
        local dKey = string.format("%04d-%02d-%02d", year, month, d)
        if adb.days[dKey] then
            local dayAct = self:GetDayActivity(dKey, sharedCharToMain)
            if dayAct and dayAct.totalUnique > 0 then
                res.days[d] = dayAct
                res.totalDays = res.totalDays + 1
                res.sumUnique = res.sumUnique + dayAct.totalUnique
                if dayAct.totalUnique > res.monthMax then
                    res.monthMax = dayAct.totalUnique
                end
            end
        end
    end

    res.avgDaily = res.totalDays > 0 and math.floor((res.sumUnique / res.totalDays) + 0.5) or 0
    self.cache.month[ymKey] = res
    self.cache.monthTime[ymKey] = now
    return res
end

-- ============================================================================
-- Roster Audit & Drama-Preventing Inactivity Tracker
-- ============================================================================
function GuildAnalytics:GetRosterAudit(options)
    options = options or {}
    local minDaysOffline = options.minDaysOffline or 30
    local maxLevel = options.maxLevel or 60
    local onlyIfMainInactive = options.onlyIfMainInactive or false

    local numMembers = GetNumGuildMembers()
    local memberLookup = {}
    local rawMembers = {}

    for i = 1, numMembers do
        local name, rankName, rankIndex, level, _, zone, publicNote, officerNote, online, _, classFileName = GetGuildRosterInfo(i)
        if name then
            local short = GLF:ShortName(name)
            local daysOffline = 0
            if not online then
                local yOff, mOff, dOff, hOff = GetGuildRosterLastOnline(i)
                daysOffline = (yOff or 0) * 365 + (mOff or 0) * 30 + (dOff or 0)
                if daysOffline == 0 and (hOff or 0) > 0 then
                    daysOffline = 0.5
                end
            end

            local entry = {
                index = i,
                name = short,
                fullName = name,
                rankName = rankName or "Member",
                rankIndex = rankIndex or 5,
                level = level or 1,
                class = classFileName or "WARRIOR",
                zone = zone or "Unknown",
                note = publicNote or "",
                officerNote = officerNote or "",
                online = online,
                daysOffline = daysOffline,
            }
            memberLookup[short] = entry
            table.insert(rawMembers, entry)
        end
    end

    local inactiveList = {}

    for _, member in ipairs(rawMembers) do
        if not member.online and member.daysOffline >= minDaysOffline and member.level <= maxLevel then
            local id = GLF.ResolveGuildCharacterIdentity and GLF:ResolveGuildCharacterIdentity(member.fullName, member.rankName, 0, member.note, member.officerNote)
            local mainName = (id and id.mainName) or (GLF.GetMainForCharacter and GLF:GetMainForCharacter(member.name))
            local isMainActive = false

            if mainName and memberLookup[mainName] then
                local mainEntry = memberLookup[mainName]
                if mainEntry.online or mainEntry.daysOffline < minDaysOffline then
                    isMainActive = true
                end
            end

            -- Drama prevention filter: If user requested "Only if Main is also inactive",
            -- and this alt's main is active, DO NOT flag it for kick!
            local include = true
            if onlyIfMainInactive and isMainActive then
                include = false
            end

            if include then
                table.insert(inactiveList, {
                    name = member.name,
                    fullName = member.fullName,
                    level = member.level,
                    class = member.class,
                    rankName = member.rankName,
                    daysOffline = member.daysOffline,
                    note = member.note,
                    mainName = mainName,
                    isMainActive = isMainActive,
                })
            end
        end
    end

    table.sort(inactiveList, function(a, b)
        if a.daysOffline ~= b.daysOffline then
            return a.daysOffline > b.daysOffline
        end
        return a.level < b.level
    end)

    return inactiveList
end

-- ============================================================================
-- 14-Day Main-Based Unique Player Addon Adoption KPI & Whole-Guild Mains Stat
-- ============================================================================
function GuildAnalytics:GetAdoptionKPI()
    local nowCpu = GetTime()
    if self.cache.kpi and (nowCpu - self.cache.kpiTime < 30) then
        return self.cache.kpi
    end

    local identities = self:GetCachedGuildIdentities()
    local numMembers = GetNumGuildMembers()
    local uniqueGuildMains = {}
    local uniqueActiveMains = {}
    local addonActiveMains = {}
    local versionCounts = {}
    local now = GetServerTime()
    local activeThreshold = now - (14 * 86400)
    local weekThreshold = now - (7 * 86400)
    local newAdoptionsThisWeek = 0

    local addonUsers = (GLF.db and GLF.db.addonUsers) or {}
    local addonVersions = (GLF.db and GLF.db.addonUserVersions) or {}
    local addonFirstSeen = (GLF.db and GLF.db.addonUserFirstSeen) or {}

    for i = 1, numMembers do
        local name, rankName, rankIndex, _, _, _, publicNote, officerNote, online = GetGuildRosterInfo(i)
        if name then
            local cleanFullName = (GLF.CanonicalMemberName and GLF:CanonicalMemberName(name)) or name
            local identity = identities[name] and identities[name].identity

            -- 1. Full Guild Main Resolution (Entire 394-member guild)
            if identity then
                if not identity.isAlt then
                    uniqueGuildMains[cleanFullName] = true
                elseif identity.mainName then
                    uniqueGuildMains[identity.mainName] = true
                end
                -- Note: if identity.isAlt and not identity.mainName (Unlinked alt),
                -- it is NOT added as a Main, accurately reducing the count!
            else
                uniqueGuildMains[cleanFullName] = true
            end

            -- 2. 14-Day Active Scope for Addon Adoption
            local daysOffline = 0
            if not online then
                local yOff, mOff, dOff = GetGuildRosterLastOnline(i)
                daysOffline = (yOff or 0) * 365 + (mOff or 0) * 30 + (dOff or 0)
            end

            if online or daysOffline <= 14 then
                local activeMainName = cleanFullName
                if identity and identity.isAlt and identity.mainName then
                    activeMainName = identity.mainName
                end

                if not (identity and identity.isAlt and not identity.mainName) then
                    uniqueActiveMains[activeMainName] = true
                end

                -- Check if this character or their main runs the addon
                local short = GLF:ShortName(cleanFullName)
                local mainShort = GLF:ShortName(activeMainName)
                local isAddonUser = false
                local lastSeenTime = addonUsers[short] or addonUsers[cleanFullName] or addonUsers[mainShort] or addonUsers[activeMainName] or 0
                if lastSeenTime >= activeThreshold or GLF:IsSamePlayer(cleanFullName, GLF:GetPlayerShortName()) then
                    isAddonUser = true
                end

                if isAddonUser then
                    if not addonActiveMains[activeMainName] then
                        addonActiveMains[activeMainName] = true
                        local ver = addonVersions[short] or addonVersions[cleanFullName] or addonVersions[mainShort] or addonVersions[activeMainName] or GLF.version or "1.7.4"
                        versionCounts[ver] = (versionCounts[ver] or 0) + 1

                        local fSeen = addonFirstSeen[short] or addonFirstSeen[cleanFullName] or addonFirstSeen[mainShort] or addonFirstSeen[activeMainName] or 0
                        if fSeen >= weekThreshold then
                            newAdoptionsThisWeek = newAdoptionsThisWeek + 1
                        end
                    end
                end
            end
        end
    end

    local totalGuildMainsCount = 0
    for _ in pairs(uniqueGuildMains) do totalGuildMainsCount = totalGuildMainsCount + 1 end

    local totalActiveCount = 0
    for _ in pairs(uniqueActiveMains) do totalActiveCount = totalActiveCount + 1 end

    local addonMainsCount = 0
    for _ in pairs(addonActiveMains) do addonMainsCount = addonMainsCount + 1 end

    local pct = totalActiveCount > 0 and math.floor((addonMainsCount / totalActiveCount) * 100) or 0

    return {
        totalGuildMains = totalGuildMainsCount,
        totalActiveMains = totalActiveCount,
        addonActiveMains = addonMainsCount,
        adoptionPct = pct,
        versionCounts = versionCounts,
        newThisWeek = newAdoptionsThisWeek,
    }
end

-- ============================================================================
-- Initialization & Event Hookup
-- ============================================================================
function GuildAnalytics:Init()
    if self.initialized then return end
    self.initialized = true

    -- Prune old data upon login
    self:PruneOldDays()

    -- Register SyncEngine Handlers
    if GLF.SyncEngine and GLF.SyncEngine.RegisterHandler then
        GLF.SyncEngine:RegisterHandler("AN_HELLO", function(engine, body, channel, sender)
            GuildAnalytics:OnSyncHello(body, sender)
        end)
        GLF.SyncEngine:RegisterHandler("AN_REQ", function(engine, body, channel, sender)
            GuildAnalytics:OnSyncReq(body, sender)
        end)
        GLF.SyncEngine:RegisterHandler("AN_DATA", function(engine, body, channel, sender)
            GuildAnalytics:OnSyncData(body, sender)
        end)
    end

    -- Initial sample and periodic ticker (every 10 minutes)
    C_Timer.After(8, function()
        GuildAnalytics:SampleOnlineRoster(true)
        GuildAnalytics:BroadcastHello()
    end)

    if C_Timer.NewTicker then
        C_Timer.NewTicker(600, function()
            GuildAnalytics:SampleOnlineRoster()
        end)
    end
end

GLF:RegisterGameEvent("PLAYER_LOGIN", function()
    GuildAnalytics:Init()
end)

GLF:RegisterGameEvent("GUILD_ROSTER_UPDATE", function()
    GuildAnalytics:SampleOnlineRoster()
end)
