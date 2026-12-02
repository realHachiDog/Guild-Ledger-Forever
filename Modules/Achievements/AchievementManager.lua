-- ============================================================================
-- Guild Ledger: Forever - Modules/Achievements/AchievementManager.lua
-- Guild Achievement Engine, XP Progression, Silent Historical Sync & Auto-Tracker
-- ============================================================================

local _, GLF = ...

local AchievementManager = {}
GLF.Modules.AchievementManager = AchievementManager

-- Threshold in seconds for silent sync (achievements earned earlier are synced silently)
local SILENT_SYNC_WINDOW_SEC = 180

local activeToastFrame = nil

-- ============================================================================
-- Lifecycle & Event Registration
-- ============================================================================
function AchievementManager:Init()
    local gdb = GLF:GetGuildDB()
    if gdb and not gdb.achievements then
        gdb.achievements = {
            rev = 0,
            completed = {},
            counters = {},
            totalXP = 0,
            cachedLevel = 1,
        }
    end

    -- ------------------------------------------------------------------------
    -- Boss Defeat Detection Engine (Taint-Free, Ultra-Low CPU O(1) Hash Table Lookup)
    -- ------------------------------------------------------------------------
    local recentBossDefeats = {}
    local bossLookup = nil
    local nonBossLookup = {}

    local function EnsureBossLookup()
        if bossLookup then return end
        bossLookup = {}
        if GLF.Data and GLF.Data.Achievements then
            for _, ach in ipairs(GLF.Data.Achievements) do
                if ach.bossNames then
                    for _, bName in ipairs(ach.bossNames) do
                        bossLookup[string.lower(bName)] = true
                    end
                end
            end
        end
    end

    local function CheckAndRecordBossKill(victimName)
        if not victimName or victimName == "" then return end
        local isInst, instType = IsInInstance()
        if not isInst or (instType ~= "party" and instType ~= "raid") then return end

        local cleanName = string.lower(victimName)
        if nonBossLookup[cleanName] then return end

        local now = GetTime()
        if recentBossDefeats[cleanName] and (now - recentBossDefeats[cleanName]) < 60 then
            return -- Already recorded within last minute
        end

        EnsureBossLookup()

        local isBoss = false
        if bossLookup[cleanName] then
            isBoss = true
        else
            -- Substring fallback for title prefixes (e.g. "Overlord Runok")
            for bNameLower, _ in pairs(bossLookup) do
                if string.find(cleanName, bNameLower, 1, true) then
                    isBoss = true
                    bossLookup[cleanName] = true -- Cache full match for future O(1) hits
                    break
                end
            end
        end

        if not isBoss then
            nonBossLookup[cleanName] = true
            return
        end

        recentBossDefeats[cleanName] = now
        self:OnBossDefeated(victimName)
    end

    -- Vector 1: Native Blizzard Raid Boss Events
    GLF:RegisterGameEvent("BOSS_KILL", function(_, encounterID, name)
        CheckAndRecordBossKill(name)
    end)

    GLF:RegisterGameEvent("ENCOUNTER_END", function(_, encounterID, name, _, _, success)
        if success == 1 then
            CheckAndRecordBossKill(name)
        end
    end)

    -- Vector 2: Target Selection of Dead Boss (100% taint-free, 0 CPU overhead when running)
    GLF:RegisterGameEvent("PLAYER_TARGET_CHANGED", function()
        local isInst, instType = IsInInstance()
        if not isInst or (instType ~= "party" and instType ~= "raid") then return end
        if not UnitExists("target") or not UnitIsDead("target") then return end
        local tName = UnitName("target")
        if tName and tName ~= "" then
            CheckAndRecordBossKill(tName)
        end
    end)

    -- Vector 3: Boss Looting Inspection (Fires strictly when opening corpse loot window)
    GLF:RegisterGameEvent("LOOT_OPENED", function()
        local isInst, instType = IsInInstance()
        if not isInst or (instType ~= "party" and instType ~= "raid") then return end
        if UnitExists("target") and UnitIsDead("target") then
            local tName = UnitName("target")
            if tName and tName ~= "" then
                CheckAndRecordBossKill(tName)
            end
        end
    end)

    -- Hook guild roster updates for member milestones (throttled to max once every 300s to avoid roster scan spikes)
    local achRosterTimer = nil
    local lastRosterAchCheck = 0
    GLF:RegisterGameEvent("GUILD_ROSTER_UPDATE", function()
        if achRosterTimer then return end
        local now = GetTime()
        if (now - lastRosterAchCheck) < 300 then return end
        achRosterTimer = C_Timer.After(5.0, function()
            achRosterTimer = nil
            lastRosterAchCheck = GetTime()
            self:CheckRosterAchievements()
        end)
    end)

    -- Hook internal ledger & work order events
    GLF:On("GLF_LEDGER_UPDATED", function()
        self:CheckTreasuryAchievements()
    end)

    GLF:On("GLF_WORKORDERS_UPDATED", function()
        self:CheckWorkOrderAchievements()
    end)
    GLF:On("GLF_WORK_ORDER_COMPLETED", function()
        self:CheckWorkOrderAchievements()
    end)

    GLF:On("GLF_PROFESSIONS_UPDATED", function()
        self:CheckProfessionAchievements()
    end)
    GLF:On("GLF_PROFESSION_UPDATED", function()
        self:CheckProfessionAchievements()
    end)

    -- Initialize baseline achievements and counters immediately & silently
    self:CheckDungeonAchievements()
    self:CheckAllPassiveAchievements()
    self:RecalculateGuildXP()
end

-- ============================================================================
-- Helper: Group Guild Membership Checks
-- ============================================================================
function AchievementManager:GetGuildMembersInGroup()
    if not IsInGroup() then return 1, { GLF:GetPlayerShortName() } end
    local count = 0
    local names = {}
    local isRaid = IsInRaid()

    if isRaid then
        local numMembers = GetNumGroupMembers() or 0
        for i = 1, numMembers do
            local unit = "raid" .. i
            if UnitExists(unit) and UnitIsInMyGuild(unit) then
                count = count + 1
                local uName = GLF.GetUnitFullName and GLF:GetUnitFullName(unit) or UnitName(unit)
                if uName then table.insert(names, uName) end
            end
        end
    else
        -- 5-man party: "player" is the local player, party1..(numMembers-1) are peers
        if IsInGuild() then
            count = count + 1
            local uName = GLF.GetUnitFullName and GLF:GetUnitFullName("player") or GLF:GetPlayerShortName()
            table.insert(names, uName)
        end
        local numMembers = GetNumGroupMembers() or 0
        for i = 1, math.max(0, numMembers - 1) do
            local unit = "party" .. i
            if UnitExists(unit) and UnitIsInMyGuild(unit) then
                count = count + 1
                local uName = GLF.GetUnitFullName and GLF:GetUnitFullName(unit) or UnitName(unit)
                if uName then table.insert(names, uName) end
            end
        end
    end
    return count, names
end

function AchievementManager:IsGuildGroupQualified(requiredCount)
    local inGuild, _ = self:GetGuildMembersInGroup()
    if IsInRaid() then
        -- Raids: at least 60% of current group or required threshold
        return inGuild >= (requiredCount or 8)
    else
        -- 5-man dungeons: at least 3 guild members (60% guild majority)
        return inGuild >= (requiredCount or 3)
    end
end

-- ============================================================================
-- Group Leader Election for Boss Kill Announcements
-- ============================================================================
function AchievementManager:IsDesignatedPartyAnnouncer(guildMembersInGroup)
    if not IsInGroup() then return true end
    local myName = GLF:GetPlayerShortName()

    -- 1. Check if local player is group leader
    if UnitIsGroupLeader and UnitIsGroupLeader("player") then
        return true
    end

    local leaderName = nil
    local numGroup = GetNumGroupMembers() or 0
    local isRaid = IsInRaid()
    for i = 1, numGroup do
        local unit = (isRaid and ("raid" .. i)) or ("party" .. i)
        if UnitIsGroupLeader(unit) then
            local uName = GetUnitName(unit, true)
            if uName then
                leaderName = GLF:ShortName(uName)
            end
            break
        end
    end

    -- If leader is in our guild and it's not us, yield announcement to the leader
    if leaderName and GLF.GetAllGuildRosterMap then
        local rMap = GLF:GetAllGuildRosterMap()
        if rMap and (rMap[leaderName] or rMap[GLF:CanonicalMemberName(leaderName)]) then
            return false
        end
    end

    -- 2. If leader is a pug (not in guild), elect lowest alphabetical guild member in party
    if guildMembersInGroup and #guildMembersInGroup > 0 then
        local sorted = {}
        for _, m in ipairs(guildMembersInGroup) do
            table.insert(sorted, m)
        end
        table.sort(sorted)
        return GLF:IsSamePlayer(sorted[1], myName)
    end

    return true
end

-- ============================================================================
-- Native Boss Kill Processing (Invoked by BOSS_KILL and ENCOUNTER_END)
-- ============================================================================
function AchievementManager:OnBossDefeated(bossName)
    if not bossName or bossName == "" then return end

    -- Check if player is in a qualified guild group (at least 3 members)
    if not self:IsGuildGroupQualified(3) then return end

    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.achievements then return end

    local isInstance, instanceType = IsInInstance()
    if not isInstance or (instanceType ~= "party" and instanceType ~= "raid") then
        return
    end

    local cleanVictim = string.lower(bossName)

    -- 1. Check all dungeon / raid achievements
    for _, ach in ipairs(GLF.Data.Achievements) do
        if ach.type == "DUNGEON_KILL" and ach.bossNames and not self:IsCompleted(ach.id) then
            for _, bName in ipairs(ach.bossNames) do
                if string.find(cleanVictim, string.lower(bName), 1, true) then
                    local _, members = self:GetGuildMembersInGroup()
                    local earnedStr = (#members > 0) and ("Party (" .. table.concat(members, ", ") .. ")") or GLF:GetPlayerShortName()

                    -- Single Party Announcer: prevent multiple guild members in same party simultaneously broadcasting
                    local isAnnouncer = self:IsDesignatedPartyAnnouncer(members)
                    self:UnlockAchievement(ach.id, earnedStr, false, nil, not isAnnouncer)
                    break
                end
            end
        end
    end

    -- 2. Increment general dungeon boss kill counter for qualified guild groups in an instance
    local currentKills = (gdb.achievements.counters["dungeonBossKills"] or 0) + 1
    gdb.achievements.counters["dungeonBossKills"] = currentKills

    -- Check tiered boss kill achievements (Dungeon Delvers I..IV)
    self:CheckTieredBossKillAchievements()

    -- Single Announcer: prevent all 20-40 raid members simultaneously broadcasting their entire achievement book!
    local _, gMembers = self:GetGuildMembersInGroup()
    if self:IsDesignatedPartyAnnouncer(gMembers) then
        self:BroadcastCompletedAchievements("GUILD")
    end
    GLF:Emit("GLF_ACHIEVEMENTS_UPDATED")
end

function AchievementManager:CheckDungeonAchievements()
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.achievements then return end

    gdb.achievements.counters = gdb.achievements.counters or {}

    -- Retroactive recovery: count completed dungeon runs
    local completedRuns = 0
    for _, ach in ipairs(GLF.Data.Achievements) do
        if (ach.category == "CLASSIC_DUNGEONS" or ach.category == "FOREVER_DUNGEONS") and self:IsCompleted(ach.id) then
            completedRuns = completedRuns + 1
        end
    end

    -- Each completed dungeon achievement represents at least 3-4 boss kills
    local minKills = completedRuns * 4
    local currentKills = gdb.achievements.counters["dungeonBossKills"] or 0
    if minKills > currentKills then
        gdb.achievements.counters["dungeonBossKills"] = minKills
        currentKills = minKills
    end

    self:CheckTieredBossKillAchievements()
end

function AchievementManager:CheckTieredBossKillAchievements()
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.achievements or not gdb.achievements.counters then return end
    local currentKills = gdb.achievements.counters["dungeonBossKills"] or 0

    for _, ach in ipairs(GLF.Data.Achievements) do
        if ach.type == "BOSS_COUNTER" and ach.targetValue and not self:IsCompleted(ach.id) then
            if currentKills >= ach.targetValue then
                self:UnlockAchievement(ach.id, "Guild Dungeon Force", true)
            end
        end
    end
end

-- ============================================================================
-- Passive Milestone Trackers (Treasury, Roster, Professions, Work Orders)
-- ============================================================================
function AchievementManager:CheckTreasuryAchievements()
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.treasury then return end

    local balanceCopper = tonumber(gdb.treasury.bankBalanceCopper) or 0
    local depositCount = 0
    if gdb.treasury.transactions then
        for _, tx in pairs(gdb.treasury.transactions) do
            if (tx.type == "DEPOSIT" or tx.type == "DONATE") and (tonumber(tx.amount) or 0) > 0 then
                depositCount = depositCount + 1
            end
        end
    end

    for _, ach in ipairs(GLF.Data.Achievements) do
        if not self:IsCompleted(ach.id) then
            if ach.type == "TREASURY_GOLD" and ach.targetValue and balanceCopper >= ach.targetValue then
                self:UnlockAchievement(ach.id, "Guild Treasury", true)
            elseif ach.type == "TREASURY_DEPOSITS" and ach.targetValue and depositCount >= ach.targetValue then
                self:UnlockAchievement(ach.id, "Guild Benefactors", true)
            end
        end
    end
end

function AchievementManager:CheckRosterAchievements()
    if not IsInGuild() or not GetNumGuildMembers then return end

    -- Early exit: Check if all roster achievements are already unlocked before doing any work!
    local anyPending = false
    if GLF.Data and GLF.Data.Achievements then
        for _, ach in ipairs(GLF.Data.Achievements) do
            if (ach.type == "ROSTER_COUNT" or ach.type == "ROSTER_LV60" or ach.type == "CLASS_DIVERSITY") and not self:IsCompleted(ach.id) then
                anyPending = true
                break
            end
        end
    end
    if not anyPending then return end

    local numMembers = GetNumGuildMembers() or 0
    local lv60Count = 0
    local classesAt60 = {}

    for i = 1, numMembers do
        local _, _, _, level, class, _, _, _, _, _, classFileName = GetGuildRosterInfo(i)
        classFileName = classFileName or (class and string.upper(class))
        level = tonumber(level) or 0
        if level >= 60 then
            lv60Count = lv60Count + 1
            if classFileName then
                classesAt60[classFileName] = true
            end
        end
    end

    local classDiversityMet = (
        classesAt60["WARRIOR"] and
        classesAt60["PRIEST"] and
        classesAt60["MAGE"] and
        classesAt60["ROGUE"] and
        classesAt60["HUNTER"] and
        classesAt60["WARLOCK"] and
        classesAt60["DRUID"] and
        (classesAt60["PALADIN"] or classesAt60["SHAMAN"])
    )

    for _, ach in ipairs(GLF.Data.Achievements) do
        if not self:IsCompleted(ach.id) then
            if ach.type == "ROSTER_COUNT" and ach.targetValue and numMembers >= ach.targetValue then
                self:UnlockAchievement(ach.id, "Guild Membership", true)
            elseif ach.type == "ROSTER_LV60" and ach.targetValue and lv60Count >= ach.targetValue then
                self:UnlockAchievement(ach.id, "Guild Veterans", true)
            elseif ach.type == "CLASS_DIVERSITY" and classDiversityMet then
                self:UnlockAchievement(ach.id, "Diverse Roster", true)
            end
        end
    end
end

function AchievementManager:CheckProfessionAchievements()
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.professions or not gdb.professions.members then return end

    local primaryProfs = {
        ["Blacksmithing"] = false,
        ["Leatherworking"] = false,
        ["Tailoring"] = false,
        ["Alchemy"] = false,
        ["Engineering"] = false,
        ["Enchanting"] = false,
    }

    local distinctMembers300 = {}

    for pName, memberData in pairs(gdb.professions.members) do
        if memberData.skills then
            for profKey, skillData in pairs(memberData.skills) do
                local rank = tonumber(skillData.rank) or 0
                if rank >= 300 then
                    distinctMembers300[pName] = true
                    for neededProf, _ in pairs(primaryProfs) do
                        if string.find(profKey, neededProf) then
                            primaryProfs[neededProf] = true
                        end
                    end
                end
            end
        end
    end

    local allPrimaryDone = true
    for _, done in pairs(primaryProfs) do
        if not done then allPrimaryDone = false break end
    end

    local count300 = 0
    for _ in pairs(distinctMembers300) do count300 = count300 + 1 end

    for _, ach in ipairs(GLF.Data.Achievements) do
        if not self:IsCompleted(ach.id) then
            if ach.type == "PROFESSION_MAX_ALL" and allPrimaryDone then
                self:UnlockAchievement(ach.id, "Guild Artisans", true)
            elseif ach.type == "PROFESSION_ARTISAN_COUNT" and ach.targetValue and count300 >= ach.targetValue then
                self:UnlockAchievement(ach.id, "Artisan Guild", true)
            end
        end
    end
end

function AchievementManager:CheckWorkOrderAchievements()
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.professions or not gdb.professions.workOrders then return end

    local completedCount = 0
    for _, order in pairs(gdb.professions.workOrders) do
        if order.status == "COMPLETED" or order.status == "FULFILLED" then
            completedCount = completedCount + 1
        end
    end

    for _, ach in ipairs(GLF.Data.Achievements) do
        if ach.type == "WORK_ORDERS" and ach.targetValue and not self:IsCompleted(ach.id) then
            if completedCount >= ach.targetValue then
                self:UnlockAchievement(ach.id, "Crafting Order Team", true)
            end
        end
    end
end

function AchievementManager:CheckMetaAchievements()
    for _, ach in ipairs(GLF.Data.Achievements) do
        if ach.type == "META" and ach.requiredAchIds and not self:IsCompleted(ach.id) then
            local allDone = true
            for _, reqId in ipairs(ach.requiredAchIds) do
                if not self:IsCompleted(reqId) then
                    allDone = false
                    break
                end
            end
            if allDone then
                self:UnlockAchievement(ach.id, "Master Guild Party", true)
            end
        end
    end
end

function AchievementManager:CheckAllPassiveAchievements()
    self:CheckTreasuryAchievements()
    self:CheckRosterAchievements()
    self:CheckProfessionAchievements()
    self:CheckWorkOrderAchievements()
    self:CheckMetaAchievements()
end

-- ============================================================================
-- Status & Progress Helpers
-- ============================================================================
function AchievementManager:IsCompleted(achId)
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.achievements or not gdb.achievements.completed then return false end
    return gdb.achievements.completed[achId] ~= nil
end

function AchievementManager:GetCompletionInfo(achId)
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.achievements or not gdb.achievements.completed then return nil end
    return gdb.achievements.completed[achId]
end

function AchievementManager:GetProgress(achId)
    local ach = GLF.Data.GetAchievement(achId)
    if not ach then return 0, 1, false end

    if self:IsCompleted(achId) then
        return ach.targetValue or 1, ach.targetValue or 1, true
    end

    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.achievements then return 0, ach.targetValue or 1, false end

    if ach.type == "BOSS_COUNTER" and ach.counterKey then
        local val = gdb.achievements.counters[ach.counterKey] or 0
        return math.min(val, ach.targetValue or 1), ach.targetValue or 1, false
    elseif ach.type == "TREASURY_GOLD" then
        local bal = (gdb.treasury and gdb.treasury.bankBalanceCopper) or 0
        return math.min(bal, ach.targetValue or 1), ach.targetValue or 1, false
    elseif ach.type == "TREASURY_DEPOSITS" then
        local cnt = 0
        if gdb.treasury and gdb.treasury.transactions then
            for _, tx in pairs(gdb.treasury.transactions) do
                if (tx.type == "DEPOSIT" or tx.type == "DONATE") and (tonumber(tx.amount) or 0) > 0 then
                    cnt = cnt + 1
                end
            end
        end
        return math.min(cnt, ach.targetValue or 1), ach.targetValue or 1, false
    elseif ach.type == "ROSTER_COUNT" then
        local num = (GetNumGuildMembers and GetNumGuildMembers()) or 0
        return math.min(num, ach.targetValue or 1), ach.targetValue or 1, false
    elseif ach.type == "WORK_ORDERS" then
        local cnt = 0
        if gdb.professions and gdb.professions.workOrders then
            for _, order in pairs(gdb.professions.workOrders) do
                if order.status == "COMPLETED" or order.status == "FULFILLED" then cnt = cnt + 1 end
            end
        end
        return math.min(cnt, ach.targetValue or 1), ach.targetValue or 1, false
    elseif ach.type == "META" and ach.requiredAchIds then
        local done = 0
        for _, reqId in ipairs(ach.requiredAchIds) do
            if self:IsCompleted(reqId) then done = done + 1 end
        end
        return done, #ach.requiredAchIds, false
    end

    return 0, 1, false
end

-- ============================================================================
-- Recalculate Guild Total XP & Guild Level
-- ============================================================================
function AchievementManager:RecalculateGuildXP()
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.achievements then return 1, 0, 1000, 0, 0 end

    local total = 0
    for achId, _ in pairs(gdb.achievements.completed) do
        local def = GLF.Data.GetAchievement(achId)
        if def and def.xp then
            total = total + def.xp
        end
    end

    local oldLevel = gdb.achievements.cachedLevel or 1
    local level, inLevel, needed, pct = GLF.Data.CalculateGuildLevel(total)

    gdb.achievements.totalXP = total
    gdb.achievements.cachedLevel = level

    return level, inLevel, needed, pct, total, oldLevel
end

-- ============================================================================
-- Core Unlock Logic: Handles Live Celebrations vs. Silent Historical Sync
-- ============================================================================
function AchievementManager:UnlockAchievement(achId, earnedBy, isSilent, completedAt, skipBroadcast)
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.achievements then return end

    if gdb.achievements.completed[achId] then
        return -- Already unlocked
    end

    local ach = GLF.Data.GetAchievement(achId)
    if not ach then return end

    local now = GetServerTime()
    completedAt = tonumber(completedAt) or now
    earnedBy = earnedBy or GLF:GetPlayerShortName()

    -- SILENT SYNC ENFORCEMENT:
    -- If completed earlier than the threshold window, force silent mode (NO toast, NO sound, NO chat spam!)
    if isSilent == nil then
        if (now - completedAt) > SILENT_SYNC_WINDOW_SEC then
            isSilent = true
        else
            isSilent = false
        end
    end

    gdb.achievements.completed[achId] = {
        completedAt = completedAt,
        earnedBy = earnedBy,
    }

    -- CRITICAL ANTI-LOOP FIX: Only increment revision on new local player actions,
    -- NEVER during incoming network sync / batch unpacking!
    if not isSilent then
        gdb.achievements.rev = (gdb.achievements.rev or 0) + 1
        gdb.syncState.achievementsRev = gdb.achievements.rev
    end

    local level, inLevel, needed, pct, totalXP, oldLevel = self:RecalculateGuildXP()

    -- Check if completing this unlocks any meta achievements
    self:CheckMetaAchievements()

    -- Visual & Audio Presentation (ONLY when NOT silent!)
    if not isSilent then
        -- 1. Play Achievement Fanfare Sound (Respects Settings Toggle)
        self:PlayAchievementSound()

        -- 2. Show stylish Toast Banner
        self:ShowAchievementToast(ach, earnedBy)

        -- 3. Local announcement to chat
        local xpStr = GLF:FormatNumber(ach.xp)
        local chatMsg = string.format("|cffE5B842[Guild Achievement]|r |cffFFD700%s|r unlocked by |cffFFFFFF%s|r! (+%s Guild XP)", ach.title, earnedBy, xpStr)
        DEFAULT_CHAT_FRAME:AddMessage(chatMsg)

        -- 4. Level Up Fanfare if milestone crossed
        if level > oldLevel then
            C_Timer.After(2.5, function()
                if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.LEVEL_UP or 620) end
                local lvlMsg = string.format("|cffE5B842[Guild Ledger]|r Congratulations! The guild has reached |cffFFD700Guild Level %d|r!", level)
                DEFAULT_CHAT_FRAME:AddMessage(lvlMsg)
            end)
        end

        -- 5. Broadcast to online guild peers (only if not designated party non-announcer)
        if not skipBroadcast and GLF.SyncEngine then
            local payload = GLF.SyncEngine:EncodeMap({
                id = achId,
                at = completedAt,
                by = earnedBy,
                rev = gdb.achievements.rev,
            })
            GLF.SyncEngine:QueueMessage("ACH_UNLOCK", payload, "GUILD")
        end
    end

    GLF:Emit("GLF_ACHIEVEMENT_UNLOCKED", achId)
end

-- ============================================================================
-- Sync Handlers
-- ============================================================================
function AchievementManager:OnSyncUnlock(data, sender)
    local achId = data.id
    if not achId then return end

    local completedAt = tonumber(data.at) or GetServerTime()
    local earnedBy = data.by or sender
    local peerRev = tonumber(data.rev) or 0

    local gdb = GLF:GetGuildDB()
    if gdb and gdb.achievements and peerRev > (gdb.achievements.rev or 0) then
        gdb.achievements.rev = peerRev
        gdb.syncState.achievementsRev = peerRev
    end

    -- Pass isSilent = true so incoming peer unlock does NOT increment rev again (prevents ping-pong loop!)
    self:UnlockAchievement(achId, earnedBy, true, completedAt)

    -- Play local live celebration for peer's unlock
    local ach = GLF.Data.GetAchievement(achId)
    if ach then
        self:PlayAchievementSound()
        self:ShowAchievementToast(ach, earnedBy)
        local xpStr = GLF:FormatNumber(ach.xp)
        local chatMsg = string.format("|cffE5B842[Guild Achievement]|r |cffFFD700%s|r unlocked by |cffFFFFFF%s|r! (+%s Guild XP)", ach.title, earnedBy, xpStr)
        DEFAULT_CHAT_FRAME:AddMessage(chatMsg)
    end
end

function AchievementManager:BroadcastCompletedAchievements(channel, target)
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.achievements or not gdb.achievements.completed then return end

    local list = {}
    for achId, info in pairs(gdb.achievements.completed) do
        table.insert(list, achId .. ":" .. tostring(info.completedAt or 0) .. ":" .. (info.earnedBy or ""))
    end

    if #list == 0 then
        -- Send empty batch with current revision so peer updates its achRev and stops querying ACH_REQ!
        local payload = GLF.SyncEngine:EncodeMap({
            batch = "",
            rev = gdb.achievements.rev or 0,
            bossKills = gdb.achievements.counters and gdb.achievements.counters["dungeonBossKills"] or 0,
        })
        GLF.SyncEngine:QueueMessage("ACH_BATCH", payload, channel, target)
        return
    end

    -- Send in compact batches of 8 achievements per packet to stay well within wire limit
    local batch = {}
    for i, item in ipairs(list) do
        table.insert(batch, item)
        if #batch >= 8 or i == #list then
            local wire = table.concat(batch, ";")
            local payload = GLF.SyncEngine:EncodeMap({
                batch = wire,
                rev = gdb.achievements.rev or 0,
                bossKills = gdb.achievements.counters and gdb.achievements.counters["dungeonBossKills"] or 0,
            })
            GLF.SyncEngine:QueueMessage("ACH_BATCH", payload, channel, target)
            batch = {}
        end
    end
end

function AchievementManager:RequestAchievementsFromPeer(peerName)
    if not peerName or not GLF.SyncEngine then return end
    local payload = GLF.SyncEngine:EncodeMap({ req = "ALL" })
    GLF.SyncEngine:QueueMessage("ACH_REQ", payload, "WHISPER", peerName)
end

function AchievementManager:OnSyncRequest(data, channel, sender)
    if not sender or sender == "" or GLF:IsSamePlayer(sender, GLF:GetPlayerShortName()) then return end
    -- Only designated responder answers to prevent multiple peers simultaneously replying
    if GLF.SyncEngine and not GLF.SyncEngine:IsDesignatedResponder(sender) then return end
    self:BroadcastCompletedAchievements("WHISPER", sender)
end

function AchievementManager:OnSyncBatch(data, sender)
    local peerRev = tonumber(data.rev) or 0
    local gdb = GLF:GetGuildDB()
    if gdb and gdb.achievements and peerRev > (gdb.achievements.rev or 0) then
        gdb.achievements.rev = peerRev
        gdb.syncState.achievementsRev = peerRev
    end

    local wire = data.batch
    if not wire or wire == "" then return end

    for entry in string.gmatch(wire, "([^;]+)") do
        local achId, atStr, by = string.match(entry, "^([^:]+):([^:]+):?(.*)$")
        if achId then
            local completedAt = tonumber(atStr) or 0
            by = (by and by ~= "") and by or sender
            -- Batches are always historical sync -> silent = true
            self:UnlockAchievement(achId, by, true, completedAt)
        end
    end

    if data.bossKills and gdb and gdb.achievements then
        local peerKills = tonumber(data.bossKills) or 0
        gdb.achievements.counters = gdb.achievements.counters or {}
        local curKills = gdb.achievements.counters["dungeonBossKills"] or 0
        if peerKills > curKills then
            gdb.achievements.counters["dungeonBossKills"] = peerKills
            self:CheckTieredBossKillAchievements()
            GLF:Emit("GLF_ACHIEVEMENTS_UPDATED")
        end
    end
end

-- ============================================================================
-- Modern Polestar Achievement Toast Banner
-- ============================================================================
function AchievementManager:ShowAchievementToast(ach, earnedBy, isTest)
    if not ach then return end
    if not isTest and GLF.db and GLF.db.settings and GLF.db.settings.achievementToastEnabled == false then
        return
    end

    if not activeToastFrame then
        local tf = CreateFrame("Frame", "GLFAchievementToast", UIParent)
        tf:SetSize(360, 72)
        tf:SetPoint("TOP", UIParent, "TOP", 0, -80)
        tf:SetFrameStrata("HIGH")

        GLF.UI.Theme:ApplyPanelStyle(tf, { 0.07, 0.08, 0.11, 0.96 }, GLF.UI.Theme.borderGold)

        -- 1. Gold border sits BEHIND the icon on "BACKGROUND" layer
        local iconBorder = tf:CreateTexture(nil, "BACKGROUND")
        iconBorder:SetSize(46, 46)
        iconBorder:SetPoint("LEFT", tf, "LEFT", 12, 0)
        iconBorder:SetColorTexture(unpack(GLF.UI.Theme.accentGold))
        tf.iconBorder = iconBorder

        -- 2. Icon sits on "ARTWORK" layer centered on the gold border
        local icon = tf:CreateTexture(nil, "ARTWORK")
        icon:SetSize(44, 44)
        icon:SetPoint("CENTER", iconBorder, "CENTER", 0, 0)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        tf.icon = icon

        -- 3. Top gold category header
        local headerText = tf:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        if GLF.UI and GLF.UI.Theme and GLF.UI.Theme.ApplyFont then GLF.UI.Theme:ApplyFont(headerText, 11) end
        headerText:SetPoint("TOPLEFT", iconBorder, "TOPRIGHT", 12, -2)
        headerText:SetText("|cffFFD700GUILD ACHIEVEMENT UNLOCKED!|r")

        -- 4. Achievement title in crisp white
        local titleText = tf:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
        if GLF.UI and GLF.UI.Theme and GLF.UI.Theme.ApplyFont then GLF.UI.Theme:ApplyFont(titleText, 13) end
        titleText:SetPoint("TOPLEFT", headerText, "BOTTOMLEFT", 0, -3)
        titleText:SetPoint("RIGHT", tf, "RIGHT", -12, 0)
        titleText:SetJustifyH("LEFT")
        tf.titleText = titleText

        -- 5. Subtext: +XP and team / member name
        local subText = tf:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        if GLF.UI and GLF.UI.Theme and GLF.UI.Theme.ApplyFont then GLF.UI.Theme:ApplyFont(subText, 11) end
        subText:SetPoint("TOPLEFT", titleText, "BOTTOMLEFT", 0, -3)
        subText:SetPoint("RIGHT", tf, "RIGHT", -12, 0)
        subText:SetJustifyH("LEFT")
        tf.subText = subText

        -- 6. Clipped golden shine sweep & entry flash (Blizzard Achievement toast glint effect!)
        local shineClip = CreateFrame("Frame", nil, tf)
        shineClip:SetPoint("TOPLEFT", tf, "TOPLEFT", 1, -1)
        shineClip:SetPoint("BOTTOMRIGHT", tf, "BOTTOMRIGHT", -1, 1)
        shineClip:SetFrameLevel(tf:GetFrameLevel() + 5)
        if shineClip.SetClipsChildren then
            shineClip:SetClipsChildren(true)
        end

        local flashTex = shineClip:CreateTexture(nil, "OVERLAY")
        flashTex:SetAllPoints(shineClip)
        flashTex:SetColorTexture(1.0, 0.86, 0.38, 1.0)
        flashTex:SetBlendMode("ADD")
        flashTex:SetAlpha(0)
        tf.flashTex = flashTex

        -- Outer soft golden beam + crisp bright core beam sweeping left -> right
        local shineBeam = shineClip:CreateTexture(nil, "OVERLAY", nil, 1)
        shineBeam:SetSize(110, 150)
        shineBeam:SetTexture("Interface\\AddOns\\GuildLedgerForever\\Media\\Nav\\glow")
        shineBeam:SetVertexColor(1.0, 0.88, 0.42, 0.95)
        shineBeam:SetBlendMode("ADD")
        if shineBeam.SetRotation then shineBeam:SetRotation(0.38) end
        shineBeam:SetAlpha(0)
        tf.shineBeam = shineBeam

        local shineCore = shineClip:CreateTexture(nil, "OVERLAY", nil, 2)
        shineCore:SetSize(38, 150)
        shineCore:SetTexture("Interface\\AddOns\\GuildLedgerForever\\Media\\Nav\\glow")
        shineCore:SetVertexColor(1.0, 0.98, 0.85, 1.0)
        shineCore:SetBlendMode("ADD")
        if shineCore.SetRotation then shineCore:SetRotation(0.38) end
        shineCore:SetAlpha(0)
        tf.shineCore = shineCore

        if GLF.UI and GLF.UI.Theme and GLF.UI.Theme.ApplyFontToHierarchy then
            GLF.UI.Theme:ApplyFontToHierarchy(tf)
        end

        tf:Hide()
        activeToastFrame = tf
    end

    local tf = activeToastFrame
    tf.icon:SetTexture(ach.icon or "Interface\\Icons\\INV_Misc_Coin_02")
    tf.titleText:SetText(ach.title or "Achievement Unlocked")
    local xpStr = GLF:FormatNumber(ach.xp or 1000)
    tf.subText:SetText(string.format("|cff66CCFF+%s Guild XP|r  |cff8892A0| %s|r", xpStr, earnedBy or "Guild"))

    tf:SetAlpha(0)
    if tf.flashTex then tf.flashTex:SetAlpha(0) end
    if tf.shineBeam then tf.shineBeam:SetAlpha(0) end
    if tf.shineCore then tf.shineCore:SetAlpha(0) end
    tf:Show()

    -- Smooth fade-in (0.35s) + golden flash + diagonal coin-glint sweep (0.18s..1.05s & subtle reprise 2.1s..2.85s) + fade-out
    local elapsed = 0
    local function UpdateShineSweep(selfFrame, t, startT, dur, peakAlpha)
        if t < startT or t > (startT + dur) then
            return false
        end
        local p = (t - startT) / dur
        -- Smooth cubic ease-in-out
        local ease = p < 0.5 and (4 * p * p * p) or (1 - ((-2 * p + 2)^3) / 2)
        local xPos = -75 + ease * 510 -- sweeps smoothly across the 360px banner
        local env = math.sin(p * math.pi) -- 0 -> 1 -> 0 envelope
        if selfFrame.shineBeam then
            selfFrame.shineBeam:ClearAllPoints()
            selfFrame.shineBeam:SetPoint("CENTER", selfFrame, "LEFT", xPos, 0)
            selfFrame.shineBeam:SetAlpha(env * peakAlpha)
        end
        if selfFrame.shineCore then
            selfFrame.shineCore:ClearAllPoints()
            selfFrame.shineCore:SetPoint("CENTER", selfFrame, "LEFT", xPos, 0)
            selfFrame.shineCore:SetAlpha(env * math.min(1.0, peakAlpha * 1.15))
        end
        return true
    end

    tf:SetScript("OnUpdate", function(selfFrame, dt)
        elapsed = elapsed + dt
        if elapsed < 0.35 then
            selfFrame:SetAlpha(elapsed / 0.35)
        elseif elapsed < 4.2 then
            selfFrame:SetAlpha(1.0)
        elseif elapsed < 4.8 then
            selfFrame:SetAlpha(math.max(0, 1.0 - ((elapsed - 4.2) / 0.6)))
        else
            selfFrame:SetScript("OnUpdate", nil)
            selfFrame:Hide()
            return
        end

        -- Soft entry golden flash (0.0s .. 0.65s)
        if selfFrame.flashTex then
            if elapsed < 0.65 then
                local fp = elapsed / 0.65
                selfFrame.flashTex:SetAlpha(math.sin(fp * math.pi) * 0.24)
            else
                selfFrame.flashTex:SetAlpha(0)
            end
        end

        -- Diagonal golden light sweep across the toast (primary + subtle second glint)
        local sweeping = UpdateShineSweep(selfFrame, elapsed, 0.18, 0.85, 0.78)
            or UpdateShineSweep(selfFrame, elapsed, 2.05, 0.75, 0.42)
        if not sweeping then
            if selfFrame.shineBeam then selfFrame.shineBeam:SetAlpha(0) end
            if selfFrame.shineCore then selfFrame.shineCore:SetAlpha(0) end
        end
    end)
end

function AchievementManager:PlayAchievementSound(overrideKey)
    if not overrideKey and (GLF.db and GLF.db.settings and GLF.db.settings.achievementSoundEnabled == false) then
        return
    end

    local choice = overrideKey or (GLF.db and GLF.db.settings and GLF.db.settings.achievementSoundChoice) or "LEVEL_UP"
    local soundObj = nil
    for _, s in ipairs(GLF.SOUND_PRESETS or {}) do
        if s.key == choice then
            soundObj = s
            break
        end
    end
    if not soundObj then
        soundObj = { id = 888, soundKit = "LEVELUP" }
    end

    if PlaySound then
        local kitId = SOUNDKIT and soundObj.soundKit and SOUNDKIT[soundObj.soundKit]
        local ok = pcall(PlaySound, kitId or soundObj.id, "Master")
        if not ok then
            pcall(PlaySound, soundObj.id)
        end
    end
end
