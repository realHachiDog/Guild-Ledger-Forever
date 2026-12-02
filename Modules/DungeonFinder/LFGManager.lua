-- ============================================================================
-- Guild Ledger: Forever - Modules/DungeonFinder/LFGManager.lua
-- Guild-Only Dungeon Group Finder (Group Listings + Solo Queue Role Matching)
-- Includes Officer Listing Removal & Interactive Sign-Up / Decline Popups!
-- ============================================================================

local _, GLF = ...

local LFGManager = {}
GLF:RegisterModule("LFGManager", LFGManager)

-- Canonicalize name using Guild Roster (so "Hachi" and "Hachi Dog" never duplicate in LFG either)
local function CanonicalMemberName(rawName, classHint, levelHint)
    if not rawName or rawName == "" then return "Unknown" end
    if GLF.CanonicalMemberName then
        return GLF:CanonicalMemberName(rawName, classHint, levelHint)
    end
    local rMap = GLF.GetAllGuildRosterMap and GLF:GetAllGuildRosterMap()
    local rInfo = rMap and (rMap[rawName] or rMap[GLF:ShortName(rawName)])
    return (rInfo and rInfo.name) or GLF:ShortName(rawName)
end

-- Gathers the active group roster (Name, Class, Leader status, Role) for the local player's party/raid
function LFGManager:GetCurrentPartyMembers(existingMembers)
    local myName = CanonicalMemberName(GLF:GetPlayerShortName())
    local _, myClass = UnitClass("player")
    local members = {}

    local roleCache = {}
    if existingMembers then
        for _, em in ipairs(existingMembers) do
            if em.name and em.role then
                local cCanon = CanonicalMemberName(em.name, em.class, em.level)
                roleCache[cCanon] = em.role
                roleCache[em.name] = em.role
                roleCache[string.lower(GLF:ShortName(em.name))] = em.role
                roleCache[string.lower(GLF:ShortName(cCanon))] = em.role
            end
        end
    end

    local function ResolveRole(cName, cClass)
        if roleCache[cName] then return roleCache[cName] end
        local low = string.lower(GLF:ShortName(cName))
        if roleCache[low] then return roleCache[low] end
        local uClass = string.upper(cClass or "WARRIOR")
        if uClass == "MAGE" or uClass == "WARLOCK" or uClass == "HUNTER" or uClass == "ROGUE" then
            return "DPS"
        end
        return nil
    end

    local myLevel = UnitLevel("player") or 1
    local myIlvl = (GLF.GetPlayerEquippedItemLevel and GLF:GetPlayerEquippedItemLevel()) or 0

    if not IsInGroup() then
        table.insert(members, {
            name = myName,
            class = myClass or "WARRIOR",
            level = myLevel,
            ilvl = myIlvl,
            isLeader = true,
            role = ResolveRole(myName, myClass) or "DPS",
        })
        return members
    end

    local isRaid = IsInRaid()

    if isRaid then
        local numMembers = (GetNumGroupMembers and GetNumGroupMembers()) or (GetNumRaidMembers and GetNumRaidMembers()) or 40
        for i = 1, math.min(40, numMembers) do
            local name, _, _, rLevel, _, fileName, _, _, _, _, isLeader = GetRaidRosterInfo(i)
            if name then
                local cName = CanonicalMemberName(name)
                table.insert(members, {
                    name = cName,
                    class = fileName or "WARRIOR",
                    level = rLevel or 1,
                    ilvl = GLF:IsSamePlayer(cName, myName) and myIlvl or 0,
                    isLeader = isLeader and true or false,
                    role = ResolveRole(cName, fileName),
                })
            end
        end
    else
        local isLeader = UnitIsGroupLeader("player")
        table.insert(members, {
            name = myName,
            class = myClass or "WARRIOR",
            level = myLevel,
            ilvl = myIlvl,
            isLeader = isLeader and true or false,
            role = ResolveRole(myName, myClass) or "DPS",
        })

        -- Directly probe all 4 party units ("party1" .. "party4")
        -- Guaranteed to find all party members regardless of what GetNumGroupMembers() returns!
        for i = 1, 4 do
            local unit = "party" .. i
            if UnitExists(unit) then
                local uName = GLF.GetUnitFullName and GLF:GetUnitFullName(unit) or UnitName(unit)
                local _, uClass = UnitClass(unit)
                local uLeader = UnitIsGroupLeader(unit)
                local uLevel = UnitLevel(unit)
                if uName and uName ~= "" then
                    local cName = CanonicalMemberName(uName, uClass, uLevel)
                    table.insert(members, {
                        name = cName,
                        class = uClass or "WARRIOR",
                        level = (uLevel and uLevel > 0) and uLevel or 1,
                        ilvl = 0,
                        isLeader = uLeader and true or false,
                        role = ResolveRole(cName, uClass),
                    })
                end
            end
        end
    end

    return members
end

-- Evaluates assigned roles in listing.members (1 Tank, 1 Healer, 3 DPS) and automatically updates need flags
function LFGManager:RecalculateNeededRoles(listing)
    if not listing or not listing.members then return end
    local count = #listing.members
    listing.memberCount = count

    if count >= 5 then
        listing.needTank = false
        listing.needHealer = false
        listing.needDPS = false
        return
    end

    local tankCount = 0
    local healCount = 0
    local dpsCount = 0

    for _, m in ipairs(listing.members) do
        local r = m.role
        if r == "TANK" then
            tankCount = tankCount + 1
        elseif r == "HEALER" or r == "HEAL" then
            healCount = healCount + 1
        elseif r == "DPS" then
            dpsCount = dpsCount + 1
        end
    end

    -- 5-man party composition: 1 Tank, 1 Healer, 3 DPS
    if tankCount >= 1 then
        listing.needTank = false
    end
    if healCount >= 1 then
        listing.needHealer = false
    end
    if dpsCount >= 3 then
        listing.needDPS = false
    end

    -- If slots are still open and no roles are flagged, populate needed roles from open slots
    if not listing.needTank and not listing.needHealer and not listing.needDPS then
        if tankCount < 1 then
            listing.needTank = true
        elseif healCount < 1 then
            listing.needHealer = true
        elseif dpsCount < 3 then
            listing.needDPS = true
        end
    end
end

-- Allows the Party Leader to explicitly assign or override any party member's role
function LFGManager:AssignMemberRole(memberName, role)
    local gdb = GLF:GetGuildDB()
    local myName = CanonicalMemberName(GLF:GetPlayerShortName())
    local targetMember = CanonicalMemberName(memberName)

    local listing = gdb.lfg.groups[myName]
    if not listing and self._activeListingKey then
        listing = gdb.lfg.groups[self._activeListingKey]
    end

    if not listing or not listing.members then return false end

    local found = false
    for _, m in ipairs(listing.members) do
        if GLF:IsSamePlayer(m.name, targetMember) then
            m.role = role
            found = true
            break
        end
    end

    if found then
        self:RecalculateNeededRoles(listing)
        listing.updatedAt = GetServerTime()
        self:BroadcastGroupListing(listing, nil, nil, true)
        GLF:Emit("GLF_LFG_UPDATED")
        GLF:Print(string.format("Assigned |cff66CCFF%s|r to role |cffFFD700[%s]|r.", targetMember, role or "DPS"))
        return true
    end
    return false
end

-- ============================================================================
-- Grace Period & Staged Broadcast Support (Anti-Spam / Ghost Listing Protection)
-- ============================================================================
LFGManager._graceTimers = LFGManager._graceTimers or {}

function LFGManager:IsGracePeriodActive(leaderName, isPvP)
    local leader = CanonicalMemberName(leaderName or GLF:GetPlayerShortName())
    local key = (isPvP and "PVP:" or "DG:") .. leader
    return self._graceTimers[key] ~= nil
end

function LFGManager:GetGracePeriodRemaining(leaderName, isPvP)
    local leader = CanonicalMemberName(leaderName or GLF:GetPlayerShortName())
    local key = (isPvP and "PVP:" or "DG:") .. leader
    local item = self._graceTimers[key]
    if not item then return 0 end
    local remaining = math.max(0, (item.fireAt or 0) - GetTime())
    return math.ceil(remaining)
end

function LFGManager:CancelGracePeriod(leaderName, isPvP)
    local leader = CanonicalMemberName(leaderName or GLF:GetPlayerShortName())
    local key = (isPvP and "PVP:" or "DG:") .. leader
    local item = self._graceTimers[key]
    if item then
        if item.timer and item.timer.Cancel then
            item.timer:Cancel()
        end
        self._graceTimers[key] = nil
        return true
    end
    return false
end

-- Creates or updates a Guild Dungeon Group listing ("LF More")
function LFGManager:PublishGroupListing(dungeonKey, needTank, needHealer, needDPS, note, myRole)
    local gdb = GLF:GetGuildDB()
    local leader = CanonicalMemberName(GLF:GetPlayerShortName())
    local _, classFile = UnitClass("player")
    local level = UnitLevel("player") or 60
    local now = GetServerTime()

    local currentMembers = self:GetCurrentPartyMembers(gdb.lfg.groups[leader] and gdb.lfg.groups[leader].members)

    -- Assign the Leader's chosen role
    if currentMembers[1] then
        currentMembers[1].role = myRole or currentMembers[1].role or "DPS"
    end

    local listing = {
        leader = leader,
        leaderRole = myRole or (currentMembers[1] and currentMembers[1].role) or "DPS",
        class = classFile or "WARRIOR",
        level = level,
        ilvl = GLF:GetPlayerEquippedItemLevel(),
        dungeonKey = dungeonKey or "BRD",
        needTank = needTank and true or false,
        needHealer = needHealer and true or false,
        needDPS = needDPS and true or false,
        memberCount = #currentMembers,
        members = currentMembers,
        note = note or "",
        updatedAt = now,
        applicants = gdb.lfg.groups[leader] and gdb.lfg.groups[leader].applicants or {},
    }

    -- Automatically recalculate needed roles based on current party composition
    self:RecalculateNeededRoles(listing)

    gdb.lfg.groups[leader] = listing
    GLF:Emit("GLF_LFG_UPDATED")
    GLF:Print(string.format("Listed Guild Dungeon Group for |cffFFD700%s|r (%d/5 members)! Broadcasting to guild in 5 seconds...", dungeonKey, #currentMembers))

    -- Cancel any existing grace timer for this leader
    self:CancelGracePeriod(leader, false)

    -- 5-second Grace Period before broadcasting to peers & chat
    local graceKey = "DG:" .. leader
    local fireAt = GetTime() + 5.0
    local timer = C_Timer.NewTimer(5.0, function()
        self._graceTimers[graceKey] = nil
        -- Re-verify listing still exists in local DB
        local curListing = gdb.lfg.groups[leader]
        if not curListing then return end

        self:BroadcastGroupListing(curListing)
        GLF:Emit("GLF_LFG_NEW_LISTING_TOAST", curListing)

        -- Broadcast formatted announcement to Guild Chat with cooldown check
        if IsInGuild() then
            self._lastGuildAnnounceTimes = self._lastGuildAnnounceTimes or {}
            local lastTime = self._lastGuildAnnounceTimes[leader] or 0
            local cooldownSec = (GLF.Config and GLF.Config.LFG_ANNOUNCE_COOLDOWN) or 90
            local cooldownRemaining = cooldownSec - (GetServerTime() - lastTime)

            if cooldownRemaining <= 0 then
                self._lastGuildAnnounceTimes[leader] = GetServerTime()
                local dMeta = GLF:GetDungeonInfo(curListing.dungeonKey)
                local dName = (dMeta and dMeta.name) or curListing.dungeonKey or "Dungeon"
                local minLv = (dMeta and dMeta.minLevel) or 15
                local maxLv = (dMeta and dMeta.maxLevel) or 60
                local needed = {}
                if curListing.needTank then table.insert(needed, "Tank") end
                if curListing.needHealer then table.insert(needed, "Heal") end
                if curListing.needDPS then table.insert(needed, "DPS") end
                local needStr = (#needed > 0) and table.concat(needed, "/") or "Any"
                local noteStr = (curListing.note and curListing.note ~= "") and string.format(" - \"%s\"", curListing.note) or ""
                local chatMsg = string.format("[Guild Ledger LFG] %s listed for %s (%d-%d)! Need: [%s]%s (Type /glf to join)",
                    leader, dName, minLv, maxLv, needStr, noteStr)
                pcall(SendChatMessage, chatMsg, "GUILD")
            end
        end
        GLF:Emit("GLF_LFG_UPDATED")
    end)

    self._graceTimers[graceKey] = {
        timer = timer,
        fireAt = fireAt,
    }

    return listing
end

-- Creates or updates a Guild Battleground / PvP Group listing
function LFGManager:PublishPvPGroupListing(pvpKey, note, myRole)
    local gdb = GLF:GetGuildDB()
    gdb.lfg.pvpGroups = gdb.lfg.pvpGroups or {}
    local leader = CanonicalMemberName(GLF:GetPlayerShortName())
    local _, classFile = UnitClass("player")
    local level = UnitLevel("player") or 60
    local now = GetServerTime()

    local currentMembers = self:GetCurrentPartyMembers(gdb.lfg.pvpGroups[leader] and gdb.lfg.pvpGroups[leader].members)

    if currentMembers[1] then
        currentMembers[1].role = myRole or currentMembers[1].role or "DPS"
    end

    local pvpMeta = GLF:GetPvPActivityInfo(pvpKey)
    local maxSize = (pvpMeta and pvpMeta.maxSize) or 10

    local listing = {
        leader = leader,
        leaderRole = myRole or (currentMembers[1] and currentMembers[1].role) or "DPS",
        class = classFile or "WARRIOR",
        level = level,
        ilvl = GLF:GetPlayerEquippedItemLevel(),
        pvpKey = pvpKey or "WSG_19",
        category = (pvpMeta and pvpMeta.category) or "BG",
        maxSize = maxSize,
        memberCount = #currentMembers,
        members = currentMembers,
        note = note or "",
        updatedAt = now,
        applicants = gdb.lfg.pvpGroups[leader] and gdb.lfg.pvpGroups[leader].applicants or {},
    }

    gdb.lfg.pvpGroups[leader] = listing
    GLF:Emit("GLF_LFG_UPDATED")
    GLF:Print(string.format("Listed Guild PvP Group for |cffFFD700%s|r (%d/%d members)! Broadcasting to guild in 5 seconds...", (pvpMeta and pvpMeta.label) or pvpKey, #currentMembers, maxSize))

    -- Cancel any existing grace timer for this leader
    self:CancelGracePeriod(leader, true)

    -- 5-second Grace Period before broadcasting to peers & chat
    local graceKey = "PVP:" .. leader
    local fireAt = GetTime() + 5.0
    local timer = C_Timer.NewTimer(5.0, function()
        self._graceTimers[graceKey] = nil
        local curListing = gdb.lfg.pvpGroups[leader]
        if not curListing then return end

        self:BroadcastPvPGroupListing(curListing)
        GLF:Emit("GLF_LFG_NEW_LISTING_TOAST", curListing)

        if IsInGuild() then
            self._lastGuildAnnounceTimes = self._lastGuildAnnounceTimes or {}
            local lastTime = self._lastGuildAnnounceTimes[leader] or 0
            local cooldownSec = (GLF.Config and GLF.Config.LFG_ANNOUNCE_COOLDOWN) or 90
            local cooldownRemaining = cooldownSec - (GetServerTime() - lastTime)

            if cooldownRemaining <= 0 then
                self._lastGuildAnnounceTimes[leader] = GetServerTime()
                local pMeta = GLF:GetPvPActivityInfo(curListing.pvpKey)
                local pLabel = (pMeta and pMeta.label) or curListing.pvpKey or "Battleground"
                local noteStr = (curListing.note and curListing.note ~= "") and string.format(" - \"%s\"", curListing.note) or ""
                local chatMsg = string.format("[Guild Ledger PvP] %s started %s (%d/%d)!%s (Type /glf pvp to join)",
                    leader, pLabel, curListing.memberCount or 1, curListing.maxSize or 10, noteStr)
                pcall(SendChatMessage, chatMsg, "GUILD")
            end
        end
        GLF:Emit("GLF_LFG_UPDATED")
    end)

    self._graceTimers[graceKey] = {
        timer = timer,
        fireAt = fireAt,
    }

    return listing
end

-- Returns remaining cooldown seconds for re-announcing to Guild Chat (0 = ready)
function LFGManager:GetAnnounceCooldownRemaining(leaderName)
    local leader = CanonicalMemberName(leaderName or GLF:GetPlayerShortName())
    self._lastGuildAnnounceTimes = self._lastGuildAnnounceTimes or {}
    local lastTime = self._lastGuildAnnounceTimes[leader] or 0
    local now = GetServerTime()
    local cooldownSec = (GLF.Config and GLF.Config.LFG_ANNOUNCE_COOLDOWN) or 90
    local remaining = cooldownSec - (now - lastTime)
    return math.max(0, remaining)
end

-- Explicitly re-announces / reposts an active group listing to Guild Chat and bumps it in the LFG list
function LFGManager:ReannounceGroupListing(leaderName)
    local gdb = GLF:GetGuildDB()
    local myName = CanonicalMemberName(GLF:GetPlayerShortName())
    local targetLeader = CanonicalMemberName(leaderName or myName)

    local listing = gdb.lfg.groups[targetLeader]
    if not listing and self._activeListingKey then
        listing = gdb.lfg.groups[self._activeListingKey]
    end

    if not listing then
        GLF:Print("No active group listing found to repost. Create one first!")
        return false, 0
    end

    -- Check if player is the leader or a member of this party
    local isMember = GLF:IsSamePlayer(listing.leader, myName)
    if not isMember and listing.members then
        for _, m in ipairs(listing.members) do
            if GLF:IsSamePlayer(m.name, myName) then
                isMember = true
                break
            end
        end
    end

    if not isMember then
        GLF:Print("You can only repost group listings for a party you are currently in.")
        return false, 0
    end

    local remaining = self:GetAnnounceCooldownRemaining(targetLeader)
    if remaining > 0 then
        GLF:Print(string.format("Guild repost is on cooldown. Please wait |cffFFD700%d|r seconds.", remaining))
        return false, remaining
    end

    local now = GetServerTime()
    self._lastGuildAnnounceTimes[targetLeader] = now

    -- Bump listing timestamp and recalculate needed roles
    listing.updatedAt = now
    self:RecalculateNeededRoles(listing)
    self:BroadcastGroupListing(listing)

    -- Broadcast to Guild Chat
    if IsInGuild() then
        local dMeta = GLF:GetDungeonInfo(listing.dungeonKey)
        local dName = (dMeta and dMeta.name) or listing.dungeonKey or "Dungeon"
        local minLv = (dMeta and dMeta.minLevel) or 15
        local maxLv = (dMeta and dMeta.maxLevel) or 60
        local needed = {}
        if listing.needTank then table.insert(needed, "Tank") end
        if listing.needHealer then table.insert(needed, "Heal") end
        if listing.needDPS then table.insert(needed, "DPS") end
        local needStr = (#needed > 0) and table.concat(needed, "/") or "Any"
        local noteStr = (listing.note and listing.note ~= "") and string.format(" - \"%s\"", listing.note) or ""
        local chatMsg = string.format("[Guild Ledger LFG] %s listed for %s (%d-%d)! Need: [%s]%s (Type /glf to join)",
            listing.leader, dName, minLv, maxLv, needStr, noteStr)
        pcall(SendChatMessage, chatMsg, "GUILD")
    end

    GLF:Emit("GLF_LFG_UPDATED")
    GLF:Print(string.format("Reposted group for |cffFFD700%s|r in Guild Chat!", listing.dungeonKey))
    return true, 0
end

-- Removes a Group Listing (can be called by the Leader, an Officer / GM, or automatically on party disband)
function LFGManager:RemoveGroupListing(leaderName, isDisband)
    local gdb = GLF:GetGuildDB()
    local myName = CanonicalMemberName(GLF:GetPlayerShortName())
    local targetLeader = CanonicalMemberName(leaderName or myName)

    if not isDisband and targetLeader ~= myName and not GLF:IsPlayerOfficerOrGM() then
        GLF:Print("Only the Group Leader, an Officer, or the Guild Master can remove this listing.")
        return false
    end

    -- Cancel any active grace timer first (prevents delayed broadcast if deleted immediately!)
    local hadGrace = self:CancelGracePeriod(targetLeader, false) or (leaderName and self:CancelGracePeriod(leaderName, false))

    -- Record disband timestamp to drop any delayed/in-flight stale packets
    local now = GetServerTime()
    self._disbandedListings = self._disbandedListings or {}
    self._disbandedListings[targetLeader] = now
    if leaderName then
        self._disbandedListings[CanonicalMemberName(leaderName)] = now
    end

    -- Clear all matching keys from gdb.lfg.groups (handles case, realm, or canonical differences)
    local removedDungeonKey = nil
    for k, v in pairs(gdb.lfg.groups or {}) do
        local lName = (v and v.leader) or k
        if GLF:IsSamePlayer(k, targetLeader) or GLF:IsSamePlayer(lName, targetLeader)
           or (leaderName and (GLF:IsSamePlayer(k, leaderName) or GLF:IsSamePlayer(lName, leaderName))) then
            if v and v.dungeonKey then removedDungeonKey = v.dungeonKey end
            gdb.lfg.groups[k] = nil
        end
    end

    local wasMyOrActive = GLF:IsSamePlayer(targetLeader, myName)
        or (self._activeListingKey and (GLF:IsSamePlayer(self._activeListingKey, targetLeader) or (leaderName and GLF:IsSamePlayer(self._activeListingKey, leaderName))))
    if self._activeListingKey and (GLF:IsSamePlayer(self._activeListingKey, targetLeader) or (leaderName and GLF:IsSamePlayer(self._activeListingKey, leaderName))) then
        self._activeListingKey = nil
    end

    if (wasMyOrActive or removedDungeonKey) and GLF.Modules and GLF.Modules.MultimodalRouter and GLF.Modules.MultimodalRouter.ClearDungeonNav then
        GLF.Modules.MultimodalRouter:ClearDungeonNav(removedDungeonKey)
    end

    -- If cancelled during Grace Period, abort silently: NO network packets, NO chat spam, NO peer toasts!
    if hadGrace then
        GLF:Emit("GLF_LFG_UPDATED")
        GLF:Print("Cancelled Group Listing before broadcast (zero spam sent).")
        return true
    end

    if GLF.SyncEngine then
        GLF.SyncEngine:QueueMessage("LFG_G", GLF.SyncEngine:EncodeMap({
            leader = targetLeader,
            rawLeader = leaderName or targetLeader,
            removedBy = myName,
            remove = true,
            isDisband = isDisband and true or false,
            timestamp = now,
        }))
    end
    GLF:Emit("GLF_LFG_UPDATED")
    if isDisband then
        GLF:Debug("LFG: Automatically removed disbanded group listing (" .. targetLeader .. ").")
    else
        GLF:Print("Removed Dungeon Group listing (" .. targetLeader .. ").")
    end
    return true
end

function LFGManager:RemoveMyGroupListing()
    return self:RemoveGroupListing(GLF:GetPlayerShortName())
end

-- Removes a PvP / Battleground Group Listing
function LFGManager:RemovePvPGroupListing(leaderName, isDisband)
    local gdb = GLF:GetGuildDB()
    gdb.lfg.pvpGroups = gdb.lfg.pvpGroups or {}
    local myName = CanonicalMemberName(GLF:GetPlayerShortName())
    local targetLeader = CanonicalMemberName(leaderName or myName)

    if not isDisband and targetLeader ~= myName and not GLF:IsPlayerOfficerOrGM() then
        GLF:Print("Only the Group Leader, an Officer, or the Guild Master can remove this PvP listing.")
        return false
    end

    local hadGrace = self:CancelGracePeriod(targetLeader, true) or (leaderName and self:CancelGracePeriod(leaderName, true))

    local now = GetServerTime()
    self._disbandedPvPListings = self._disbandedPvPListings or {}
    self._disbandedPvPListings[targetLeader] = now
    if leaderName then
        self._disbandedPvPListings[CanonicalMemberName(leaderName)] = now
    end

    for k, v in pairs(gdb.lfg.pvpGroups or {}) do
        local lName = (v and v.leader) or k
        if GLF:IsSamePlayer(k, targetLeader) or GLF:IsSamePlayer(lName, targetLeader)
           or (leaderName and (GLF:IsSamePlayer(k, leaderName) or GLF:IsSamePlayer(lName, leaderName))) then
            gdb.lfg.pvpGroups[k] = nil
        end
    end

    if hadGrace then
        GLF:Emit("GLF_LFG_UPDATED")
        GLF:Print("Cancelled PvP Listing before broadcast (zero spam sent).")
        return true
    end

    if GLF.SyncEngine then
        GLF.SyncEngine:QueueMessage("LFG_PVP", GLF.SyncEngine:EncodeMap({
            leader = targetLeader,
            rawLeader = leaderName or targetLeader,
            removedBy = myName,
            remove = true,
            isDisband = isDisband and true or false,
            timestamp = now,
        }))
    end
    GLF:Emit("GLF_LFG_UPDATED")
    if isDisband then
        GLF:Debug("LFG: Automatically removed disbanded PvP listing (" .. targetLeader .. ").")
    else
        GLF:Print("Removed PvP Group listing (" .. targetLeader .. ").")
    end
    return true
end

function LFGManager:RemoveMyPvPGroupListing()
    return self:RemovePvPGroupListing(GLF:GetPlayerShortName())
end

-- Lists or updates the current player in the Solo Queue ("Looking for Group")
function LFGManager:PublishSoloQueue(dungeonKey, isTank, isHealer, isDPS, note)
    local gdb = GLF:GetGuildDB()
    local player = CanonicalMemberName(GLF:GetPlayerShortName())
    local _, classFile = UnitClass("player")
    local level = UnitLevel("player") or 60
    local now = GetServerTime()

    local entry = {
        player = player,
        class = classFile or "MAGE",
        level = level,
        ilvl = GLF:GetPlayerEquippedItemLevel(),
        dungeonKey = dungeonKey or "STRAT",
        isTank = isTank and true or false,
        isHealer = isHealer and true or false,
        isDPS = isDPS and true or false,
        note = note or "",
        updatedAt = now,
    }

    gdb.lfg.soloQueue[player] = entry
    self:BroadcastSoloQueue(entry)
    GLF:Emit("GLF_LFG_UPDATED")
    GLF:Print(string.format("Joined Guild Solo Queue for |cffFFD700%s|r!", dungeonKey))
    return entry
end

-- Removes a Solo Queue entry (can be called by the Player OR by any Officer / Guild Master)
function LFGManager:RemoveSoloQueueEntry(playerName)
    local gdb = GLF:GetGuildDB()
    local myName = CanonicalMemberName(GLF:GetPlayerShortName())
    local targetPlayer = CanonicalMemberName(playerName or myName)

    if targetPlayer ~= myName and not GLF:IsPlayerOfficerOrGM() then
        GLF:Print("Only the queued player, an Officer, or the Guild Master can remove this Solo Queue entry.")
        return false
    end

    gdb.lfg.soloQueue[targetPlayer] = nil
    if playerName then gdb.lfg.soloQueue[playerName] = nil end

    if GLF.SyncEngine then
        GLF.SyncEngine:QueueMessage("LFG_S", GLF.SyncEngine:EncodeMap({
            player = targetPlayer,
            rawPlayer = playerName or targetPlayer,
            removedBy = myName,
            remove = true,
        }))
    end
    GLF:Emit("GLF_LFG_UPDATED")
    GLF:Print("Removed Solo Queue entry (" .. targetPlayer .. ").")
    return true
end

function LFGManager:RemoveMySoloQueue()
    return self:RemoveSoloQueueEntry(GLF:GetPlayerShortName())
end

-- Applies to an active Guild Group Listing with chosen Role
function LFGManager:SignUpForGroup(leaderName, role, dungeonKey)
    local gdb = GLF:GetGuildDB()
    local myName = CanonicalMemberName(GLF:GetPlayerShortName())
    local targetLeader = CanonicalMemberName(leaderName)
    local _, myClass = UnitClass("player")
    local myLevel = UnitLevel("player") or 60
    local myIlvl = GLF:GetPlayerEquippedItemLevel()
    local now = GetServerTime()

    local payload = GLF.SyncEngine:EncodeMap({
        leader = targetLeader,
        applicant = myName,
        class = myClass or "WARRIOR",
        level = myLevel,
        ilvl = myIlvl,
        role = role or "DPS",
        dungeonKey = dungeonKey or "",
        timestamp = now,
    })

    if IsInGuild() then
        GLF.SyncEngine:QueueMessage("LFG_SIGN", payload, "GUILD")
    else
        GLF.SyncEngine:QueueMessage("LFG_SIGN", payload, "WHISPER", targetLeader)
    end

    -- If applying to our own group (e.g. testing), trigger the popup immediately on the local client too!
    if GLF:IsSamePlayer(targetLeader, myName) then
        local signKey = targetLeader .. ":" .. myName .. ":" .. tostring(now)
        self._seenSignups = self._seenSignups or {}
        self._seenSignups[signKey] = true

        local appRecord = {
            name = myName,
            leader = targetLeader,
            class = myClass or "WARRIOR",
            level = myLevel,
            ilvl = myIlvl,
            role = role or "DPS",
            dungeonKey = dungeonKey or (gdb.lfg.groups[targetLeader] and gdb.lfg.groups[targetLeader].dungeonKey) or "",
            timestamp = now,
        }
        if gdb.lfg.groups[targetLeader] then
            gdb.lfg.groups[targetLeader].applicants = gdb.lfg.groups[targetLeader].applicants or {}
            gdb.lfg.groups[targetLeader].applicants[myName] = appRecord
        end
        GLF:Emit("GLF_LFG_APPLICANT_RECEIVED", appRecord)
    end

    GLF:Print(string.format("Sent dungeon group application to |cff66CCFF%s|r as |cffE5B842%s|r (%s)!", targetLeader, role or "DPS", GLF:FormatItemLevelBadge(myIlvl)))
end

-- Party Leader declines an applicant -> notifies the applicant with a popup!
function LFGManager:DeclineGroupApplicant(applicantName, dungeonKey)
    local myName = CanonicalMemberName(GLF:GetPlayerShortName())
    local targetApplicant = CanonicalMemberName(applicantName)
    local now = GetServerTime()

    local payload = GLF.SyncEngine:EncodeMap({
        leader = myName,
        applicant = targetApplicant,
        dungeonKey = dungeonKey or "",
        timestamp = now,
    })

    if IsInGuild() then
        GLF.SyncEngine:QueueMessage("LFG_DEC", payload, "GUILD")
    else
        GLF.SyncEngine:QueueMessage("LFG_DEC", payload, "WHISPER", targetApplicant)
    end

    if GLF:IsSamePlayer(targetApplicant, myName) then
        local decKey = myName .. ":" .. targetApplicant .. ":" .. tostring(now)
        self._seenDeclines = self._seenDeclines or {}
        self._seenDeclines[decKey] = true
        GLF:Emit("GLF_LFG_APPLICANT_DECLINED", {
            leader = myName,
            dungeonKey = dungeonKey or "",
        })
    end
end

function LFGManager:BroadcastGroupListing(listing, channel, target, isRosterUpdate)
    if not GLF.SyncEngine or not listing then return end

    local membersStr = ""
    local rolesStr = ""
    if listing.members and #listing.members > 0 then
        local parts = {}
        local rParts = {}
        for _, m in ipairs(listing.members) do
            local safeName = string.gsub(m.name or "Unknown", "[,:]", "")
            table.insert(parts, string.format("%s:%s", safeName, m.class or "WARRIOR"))
            if m.role and m.role ~= "" then
                table.insert(rParts, string.format("%s:%s", safeName, m.role))
            end
        end
        membersStr = table.concat(parts, ",")
        rolesStr = table.concat(rParts, ",")
    else
        membersStr = string.format("%s:%s", listing.leader, listing.class or "WARRIOR")
        if listing.leaderRole then
            rolesStr = string.format("%s:%s", listing.leader, listing.leaderRole)
        end
    end

    local payload = GLF.SyncEngine:EncodeMap({
        leader = listing.leader,
        class = listing.class,
        level = listing.level,
        ilvl = listing.ilvl or 0,
        dungeonKey = listing.dungeonKey,
        needTank = listing.needTank,
        needHealer = listing.needHealer,
        needDPS = listing.needDPS,
        memberCount = listing.memberCount or 1,
        members = membersStr,
        memberRoles = rolesStr,
        note = listing.note,
        updatedAt = listing.updatedAt,
        rosterUpdate = isRosterUpdate and true or false,
    })
    GLF.SyncEngine:QueueMessage("LFG_G", payload, channel, target)
end

function LFGManager:BroadcastPvPGroupListing(listing, channel, target, isRosterUpdate)
    if not GLF.SyncEngine or not listing then return end

    local membersStr = ""
    local rolesStr = ""
    if listing.members and #listing.members > 0 then
        local parts = {}
        local rParts = {}
        for _, m in ipairs(listing.members) do
            local safeName = string.gsub(m.name or "Unknown", "[,:]", "")
            table.insert(parts, string.format("%s:%s", safeName, m.class or "WARRIOR"))
            if m.role and m.role ~= "" then
                table.insert(rParts, string.format("%s:%s", safeName, m.role))
            end
        end
        membersStr = table.concat(parts, ",")
        rolesStr = table.concat(rParts, ",")
    else
        membersStr = string.format("%s:%s", listing.leader, listing.class or "WARRIOR")
        if listing.leaderRole then
            rolesStr = string.format("%s:%s", listing.leader, listing.leaderRole)
        end
    end

    local payload = GLF.SyncEngine:EncodeMap({
        leader = listing.leader,
        class = listing.class,
        level = listing.level,
        ilvl = listing.ilvl or 0,
        pvpKey = listing.pvpKey,
        memberCount = listing.memberCount or 1,
        members = membersStr,
        memberRoles = rolesStr,
        note = listing.note,
        updatedAt = listing.updatedAt,
        rosterUpdate = isRosterUpdate and true or false,
    })
    GLF.SyncEngine:QueueMessage("LFG_PVP", payload, channel, target)
end

function LFGManager:BroadcastSoloQueue(entry, channel, target)
    if not GLF.SyncEngine then return end
    local payload = GLF.SyncEngine:EncodeMap({
        player = entry.player,
        class = entry.class,
        level = entry.level,
        ilvl = entry.ilvl or 0,
        dungeonKey = entry.dungeonKey,
        isTank = entry.isTank,
        isHealer = entry.isHealer,
        isDPS = entry.isDPS,
        note = entry.note,
        updatedAt = entry.updatedAt,
    })
    GLF.SyncEngine:QueueMessage("LFG_S", payload, channel, target)
end

-- Deduplicate any old half-name LFG entries against full names
local function NormalizeLFGTable(tbl, keyField)
    local out = {}
    for k, v in pairs(tbl or {}) do
        local cName = CanonicalMemberName(v[keyField] or k)
        v[keyField] = cName
        if not out[cName] or (v.updatedAt or 0) >= (out[cName].updatedAt or 0) then
            out[cName] = v
        end
    end
    return out
end

function LFGManager:OnSyncMessage(msgType, data, sender)
    local gdb = GLF:GetGuildDB()
    local myName = CanonicalMemberName(GLF:GetPlayerShortName())

    if msgType == "LFG_G" then
        local leader = CanonicalMemberName(data.leader or sender)
        local incomingUpd = tonumber(data.updatedAt) or tonumber(data.timestamp) or 0

        -- Drop any packets attempting to revive a recently disbanded listing
        self._disbandedListings = self._disbandedListings or {}
        local disbandTime = self._disbandedListings[leader] or (data.rawLeader and self._disbandedListings[CanonicalMemberName(data.rawLeader)]) or 0
        if not data.remove and disbandTime > 0 and (incomingUpd <= disbandTime or (GetServerTime() - disbandTime) < 20) then
            return
        end

        if data.remove then
            self._disbandedListings[leader] = GetServerTime()
            local removedDungeonKey = nil
            for k, v in pairs(gdb.lfg.groups or {}) do
                local lName = (v and v.leader) or k
                if GLF:IsSamePlayer(k, leader) or GLF:IsSamePlayer(lName, leader)
                   or (data.rawLeader and (GLF:IsSamePlayer(k, data.rawLeader) or GLF:IsSamePlayer(lName, data.rawLeader))) then
                    if v and v.dungeonKey then removedDungeonKey = v.dungeonKey end
                    gdb.lfg.groups[k] = nil
                end
            end
            local wasActive = self._activeListingKey and (GLF:IsSamePlayer(self._activeListingKey, leader) or (data.rawLeader and GLF:IsSamePlayer(self._activeListingKey, data.rawLeader)))
            if wasActive then
                self._activeListingKey = nil
            end
            if (wasActive or removedDungeonKey) and GLF.Modules and GLF.Modules.MultimodalRouter and GLF.Modules.MultimodalRouter.ClearDungeonNav then
                GLF.Modules.MultimodalRouter:ClearDungeonNav(removedDungeonKey)
            end
            GLF:Emit("GLF_LFG_UPDATED")
            return
        end

        local existing = gdb.lfg.groups[leader]
        local incomingUpd = tonumber(data.updatedAt) or 0

        -- Drop out-of-order stale packets
        if existing and (existing.updatedAt or 0) > incomingUpd then
            return
        end

        local roleMap = {}
        if data.memberRoles and data.memberRoles ~= "" then
            for token in string.gmatch(data.memberRoles, "([^,]+)") do
                local rName, rRole = string.match(token, "^(.-):(.*)$")
                if rName and rRole then
                    roleMap[CanonicalMemberName(rName)] = rRole
                end
            end
        end

        local membersList = {}
        local hasExplicitMembers = false
        if data.members and data.members ~= "" then
            hasExplicitMembers = true
            for token in string.gmatch(data.members, "([^,]+)") do
                local mName, mClass = string.match(token, "^(.-):(.*)$")
                if mName and mName ~= "" then
                    local cName = CanonicalMemberName(mName, mClass)
                    local assignedRole = roleMap[cName]
                    if not assignedRole then
                        local uClass = string.upper(mClass or "WARRIOR")
                        if uClass == "MAGE" or uClass == "WARLOCK" or uClass == "HUNTER" or uClass == "ROGUE" then
                            assignedRole = "DPS"
                        end
                    end
                    table.insert(membersList, {
                        name = cName,
                        class = mClass or "WARRIOR",
                        isLeader = GLF:IsSamePlayer(mName, leader),
                        role = assignedRole,
                    })
                end
            end
        end

        if #membersList == 0 then
            table.insert(membersList, {
                name = leader,
                class = data.class or "WARRIOR",
                isLeader = true,
                role = roleMap[leader] or "DPS",
            })
        end

        local incomingCount = tonumber(data.memberCount) or #membersList

        -- Legacy client fallback: ONLY if the incoming packet sent NO member roster (v1.1.2 or older)
        -- and our local database already has a richer multi-member roster.
        -- When an updated client sends explicit members (even if reduced from 5 to 4 or 3), NEVER revert it!
        if not hasExplicitMembers and existing and existing.members and #existing.members > 1 and incomingCount <= 1 then
            membersList = existing.members
            incomingCount = existing.memberCount or #existing.members
        end

        local finalCount = hasExplicitMembers and #membersList or math.max(#membersList, incomingCount)

        gdb.lfg.groups[leader] = {
            leader = leader,
            class = data.class or "WARRIOR",
            level = tonumber(data.level) or 60,
            ilvl = tonumber(data.ilvl) or 0,
            dungeonKey = data.dungeonKey or "BRD",
            needTank = data.needTank and true or false,
            needHealer = data.needHealer and true or false,
            needDPS = data.needDPS and true or false,
            memberCount = finalCount,
            members = membersList,
            note = data.note or "",
            updatedAt = incomingUpd > 0 and incomingUpd or GetServerTime(),
            applicants = existing and existing.applicants or {},
        }

            -- Trigger Push Toast for peers if it's a new/fresh listing and NOT a silent roster-only sync
            local now = GetServerTime()
            local updTime = tonumber(data.updatedAt) or now
            local isRosterOnly = data.rosterUpdate and true or false
            if not isRosterOnly then
                local toastKey = leader .. ":" .. tostring(updTime)
                self._seenToasts = self._seenToasts or {}
                if not self._seenToasts[toastKey] then
                    self._seenToasts[toastKey] = true
                    if (now - updTime) < 120 and not GLF:IsSamePlayer(leader, myName) then
                        GLF:Emit("GLF_LFG_NEW_LISTING_TOAST", gdb.lfg.groups[leader])
                    end
                end
            end
            GLF:Emit("GLF_LFG_UPDATED")

    elseif msgType == "LFG_PVP" then
        gdb.lfg.pvpGroups = gdb.lfg.pvpGroups or {}
        local leader = CanonicalMemberName(data.leader or sender)
        local incomingUpd = tonumber(data.updatedAt) or tonumber(data.timestamp) or 0

        self._disbandedPvPListings = self._disbandedPvPListings or {}
        local disbandTime = self._disbandedPvPListings[leader] or (data.rawLeader and self._disbandedPvPListings[CanonicalMemberName(data.rawLeader)]) or 0
        if not data.remove and disbandTime > 0 and (incomingUpd <= disbandTime or (GetServerTime() - disbandTime) < 20) then
            return
        end

        if data.remove then
            self._disbandedPvPListings[leader] = GetServerTime()
            for k, v in pairs(gdb.lfg.pvpGroups or {}) do
                local lName = (v and v.leader) or k
                if GLF:IsSamePlayer(k, leader) or GLF:IsSamePlayer(lName, leader)
                   or (data.rawLeader and (GLF:IsSamePlayer(k, data.rawLeader) or GLF:IsSamePlayer(lName, data.rawLeader))) then
                    gdb.lfg.pvpGroups[k] = nil
                end
            end
            GLF:Emit("GLF_LFG_UPDATED")
            return
        end

        local existing = gdb.lfg.pvpGroups[leader]
        if existing and (existing.updatedAt or 0) > incomingUpd then
            return
        end

        local roleMap = {}
        if data.memberRoles and data.memberRoles ~= "" then
            for token in string.gmatch(data.memberRoles, "([^,]+)") do
                local rName, rRole = string.match(token, "^(.-):(.*)$")
                if rName and rRole then
                    roleMap[CanonicalMemberName(rName)] = rRole
                end
            end
        end

        local membersList = {}
        local hasExplicitMembers = false
        if data.members and data.members ~= "" then
            hasExplicitMembers = true
            for token in string.gmatch(data.members, "([^,]+)") do
                local mName, mClass = string.match(token, "^(.-):(.*)$")
                if mName and mName ~= "" then
                    local cName = CanonicalMemberName(mName, mClass)
                    local assignedRole = roleMap[cName] or "DPS"
                    table.insert(membersList, {
                        name = cName,
                        class = mClass or "WARRIOR",
                        isLeader = GLF:IsSamePlayer(mName, leader),
                        role = assignedRole,
                    })
                end
            end
        end

        if #membersList == 0 then
            table.insert(membersList, {
                name = leader,
                class = data.class or "WARRIOR",
                isLeader = true,
                role = roleMap[leader] or "DPS",
            })
        end

        local incomingCount = tonumber(data.memberCount) or #membersList
        local pMeta = GLF:GetPvPActivityInfo(data.pvpKey)
        local maxSize = tonumber(data.maxSize) or (pMeta and pMeta.maxSize) or 10

        gdb.lfg.pvpGroups[leader] = {
            leader = leader,
            class = data.class or "WARRIOR",
            level = tonumber(data.level) or 60,
            ilvl = tonumber(data.ilvl) or 0,
            pvpKey = data.pvpKey or "WSG_19",
            category = data.category or (pMeta and pMeta.category) or "BG",
            maxSize = maxSize,
            memberCount = math.min(maxSize, incomingCount),
            members = membersList,
            note = data.note or "",
            updatedAt = incomingUpd > 0 and incomingUpd or GetServerTime(),
            applicants = existing and existing.applicants or {},
        }

        local now = GetServerTime()
        local updTime = tonumber(data.updatedAt) or now
        local isRosterOnly = data.rosterUpdate and true or false
        if not isRosterOnly then
            local toastKey = "PVP:" .. leader .. ":" .. tostring(updTime)
            self._seenToasts = self._seenToasts or {}
            if not self._seenToasts[toastKey] then
                self._seenToasts[toastKey] = true
                if (now - updTime) < 120 and not GLF:IsSamePlayer(leader, myName) then
                    GLF:Emit("GLF_LFG_NEW_LISTING_TOAST", gdb.lfg.pvpGroups[leader])
                end
            end
        end
        GLF:Emit("GLF_LFG_UPDATED")

    elseif msgType == "LFG_S" then
        local player = CanonicalMemberName(data.player or sender)
        if data.remove then
            gdb.lfg.soloQueue[player] = nil
            if data.rawPlayer then gdb.lfg.soloQueue[data.rawPlayer] = nil end
            if data.player then gdb.lfg.soloQueue[data.player] = nil end
        else
            gdb.lfg.soloQueue[player] = {
                player = player,
                class = data.class or "MAGE",
                level = tonumber(data.level) or 60,
                ilvl = tonumber(data.ilvl) or 0,
                dungeonKey = data.dungeonKey or "STRAT",
                isTank = data.isTank and true or false,
                isHealer = data.isHealer and true or false,
                isDPS = data.isDPS and true or false,
                note = data.note or "",
                updatedAt = tonumber(data.updatedAt) or GetServerTime(),
            }
        end
        GLF:Emit("GLF_LFG_UPDATED")

    elseif msgType == "LFG_SIGN" then
        local leader = CanonicalMemberName(data.leader)
        local applicant = CanonicalMemberName(data.applicant or sender)
        local signKey = leader .. ":" .. applicant .. ":" .. tostring(data.timestamp or 0)
        self._seenSignups = self._seenSignups or {}
        if self._seenSignups[signKey] then return end
        self._seenSignups[signKey] = true

        local appRecord = {
            name = applicant,
            leader = leader,
            class = data.class or "WARRIOR",
            level = tonumber(data.level) or 60,
            ilvl = tonumber(data.ilvl) or 0,
            role = data.role or "DPS",
            dungeonKey = data.dungeonKey or (gdb.lfg.groups[leader] and gdb.lfg.groups[leader].dungeonKey) or "",
            timestamp = tonumber(data.timestamp) or GetServerTime(),
        }

        if leader and gdb.lfg.groups[leader] then
            gdb.lfg.groups[leader].applicants = gdb.lfg.groups[leader].applicants or {}
            gdb.lfg.groups[leader].applicants[applicant] = appRecord
        end

        if GLF:IsSamePlayer(leader, myName) then
            if GLF.PlayLFGSound then
                GLF:PlayLFGSound()
            elseif PlaySound and GLF.db.settings.soundAlerts then
                pcall(PlaySound, SOUNDKIT and SOUNDKIT.TELL_MESSAGE or 3081)
            end
            GLF:Emit("GLF_LFG_APPLICANT_RECEIVED", appRecord)
        end
        GLF:Emit("GLF_LFG_UPDATED")

    elseif msgType == "LFG_DEC" then
        local leader = CanonicalMemberName(data.leader or sender)
        local applicant = CanonicalMemberName(data.applicant)
        local decKey = leader .. ":" .. applicant .. ":" .. tostring(data.timestamp or 0)
        self._seenDeclines = self._seenDeclines or {}
        if self._seenDeclines[decKey] then return end
        self._seenDeclines[decKey] = true

        if GLF:IsSamePlayer(applicant, myName) then
            if PlaySound and GLF.db.settings.soundAlerts then
                pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_QUEST_CANCEL or 846)
            end
            GLF:Emit("GLF_LFG_APPLICANT_DECLINED", {
                leader = leader,
                dungeonKey = data.dungeonKey or "",
            })
        end
    end
end

local lastNormalizeTime = 0
local function MaybeNormalizeLFG(gdb)
    local now = GetTime()
    if (now - lastNormalizeTime) > 30 then
        lastNormalizeTime = now
        if gdb and gdb.lfg then
            if gdb.lfg.pvpGroups then gdb.lfg.pvpGroups = NormalizeLFGTable(gdb.lfg.pvpGroups, "leader") end
            if gdb.lfg.groups then gdb.lfg.groups = NormalizeLFGTable(gdb.lfg.groups, "leader") end
            if gdb.lfg.soloQueue then gdb.lfg.soloQueue = NormalizeLFGTable(gdb.lfg.soloQueue, "player") end
        end
    end
end

function LFGManager:GetActivePvPListings()
    local gdb = GLF:GetGuildDB()
    gdb.lfg.pvpGroups = gdb.lfg.pvpGroups or {}
    local now = GetServerTime()
    local ttl = GLF.Config.LFG_TTL_SECONDS

    MaybeNormalizeLFG(gdb)

    local pvpList = {}
    for leader, g in pairs(gdb.lfg.pvpGroups) do
        if (now - (g.updatedAt or 0)) <= ttl then
            table.insert(pvpList, g)
        else
            gdb.lfg.pvpGroups[leader] = nil
        end
    end
    table.sort(pvpList, function(a, b) return (a.updatedAt or 0) > (b.updatedAt or 0) end)
    return pvpList
end

function LFGManager:GetActiveListings()
    local gdb = GLF:GetGuildDB()
    local now = GetServerTime()
    local ttl = GLF.Config.LFG_TTL_SECONDS
    local myName = CanonicalMemberName(GLF:GetPlayerShortName())

    -- If in party/raid, dynamically reconcile roster with active listings
    if IsInGroup() then
        pcall(function() self:OnGroupRosterUpdate() end)
    end

    MaybeNormalizeLFG(gdb)

    local groups = {}
    for leader, g in pairs(gdb.lfg.groups) do
        if (now - (g.updatedAt or 0)) <= ttl then
            table.insert(groups, g)
        else
            local expiredDungeonKey = g and g.dungeonKey
            gdb.lfg.groups[leader] = nil
            if expiredDungeonKey and GLF.Modules and GLF.Modules.MultimodalRouter and GLF.Modules.MultimodalRouter.ClearDungeonNav then
                GLF.Modules.MultimodalRouter:ClearDungeonNav(expiredDungeonKey)
            end
        end
    end
    table.sort(groups, function(a, b) return (a.updatedAt or 0) > (b.updatedAt or 0) end)

    local solo = {}
    for player, s in pairs(gdb.lfg.soloQueue) do
        if (now - (s.updatedAt or 0)) <= ttl then
            table.insert(solo, s)
        else
            gdb.lfg.soloQueue[player] = nil
        end
    end
    table.sort(solo, function(a, b) return (a.updatedAt or 0) > (b.updatedAt or 0) end)

    return groups, solo
end

-- Resolves the current group leader's name (canonicalized)
function LFGManager:GetCurrentGroupLeader()
    if not IsInGroup() then
        return CanonicalMemberName(GLF:GetPlayerShortName())
    end
    if UnitIsGroupLeader("player") then
        return CanonicalMemberName(GLF:GetPlayerShortName())
    end
    if IsInRaid() then
        local numMembers = (GetNumGroupMembers and GetNumGroupMembers()) or (GetNumRaidMembers and GetNumRaidMembers()) or 40
        for i = 1, math.min(40, numMembers) do
            local name, _, _, rLevel, _, fileName, _, _, _, _, isLeader = GetRaidRosterInfo(i)
            if isLeader and name then
                return CanonicalMemberName(name, fileName, (rLevel and rLevel > 1) and rLevel or nil)
            end
        end
    else
        for i = 1, 4 do
            local unit = "party" .. i
            if UnitExists(unit) and UnitIsGroupLeader(unit) then
                local uName = GLF.GetUnitFullName and GLF:GetUnitFullName(unit) or UnitName(unit)
                local _, uClass = UnitClass(unit)
                local uLevel = UnitLevel(unit)
                if uName and uName ~= "" then
                    return CanonicalMemberName(uName, uClass, (uLevel and uLevel > 1) and uLevel or nil)
                end
            end
        end
    end
    return nil
end

-- Watches group roster changes and synchronizes the active LFG listing automatically
-- Supports both Party Leader AND Party Members (so the listing updates even if the leader hasn't updated yet!)
-- Handles member leaves, roster shrinks, needed role recalculation, and automatic delisting when disbanded!
function LFGManager:OnGroupRosterUpdate()
    local myName = CanonicalMemberName(GLF:GetPlayerShortName())
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.lfg or not gdb.lfg.groups then return end

    local inGroup = IsInGroup()

    -- ========================================================================
    -- CASE A: Player is NOT in a group (Disbanded, Left, or Solo)
    -- ========================================================================
    if not inGroup then
        if self._wasInGroup then
            self._wasInGroup = false

            -- Remove any listing owned by the local player on disband
            for k, v in pairs(gdb.lfg.groups or {}) do
                local lName = (v and v.leader) or k
                if GLF:IsSamePlayer(k, myName) or GLF:IsSamePlayer(lName, myName) then
                    self:RemoveGroupListing(lName, true)
                end
            end

            -- Clear active listing key & any active Dungeon GPS navigation on party disband/leave
            if self._activeListingKey then
                self._activeListingKey = nil
            end
            self._lastAutoRoutedGroupKey = nil
            if GLF.Modules and GLF.Modules.MultimodalRouter and GLF.Modules.MultimodalRouter.ClearDungeonNav then
                GLF.Modules.MultimodalRouter:ClearDungeonNav()
            end

            GLF:Emit("GLF_LFG_UPDATED")
        end
        return
    end

    -- ========================================================================
    -- CASE B: Player IS in a group
    -- ========================================================================
    self._wasInGroup = true
    local currentLeader = self:GetCurrentGroupLeader()

    -- Look across all active listings in gdb.lfg.groups:
    -- If ANY listing's leader matches myName or currentLeader, that listing belongs to OUR party!
    local targetLeaderKey = nil
    local targetListing = nil

    if currentLeader and gdb.lfg.groups[currentLeader] then
        targetLeaderKey = currentLeader
        targetListing = gdb.lfg.groups[currentLeader]
    elseif gdb.lfg.groups[myName] then
        targetLeaderKey = myName
        targetListing = gdb.lfg.groups[myName]
    else
        for listKey, listData in pairs(gdb.lfg.groups) do
            local lLeader = listData.leader or listKey
            if GLF:IsSamePlayer(lLeader, myName) or (currentLeader and GLF:IsSamePlayer(lLeader, currentLeader)) then
                targetLeaderKey = listKey
                targetListing = listData
                break
            end
        end
    end

    local currentMembers = self:GetCurrentPartyMembers(targetListing and targetListing.members)
    local newCount = #currentMembers

    -- Count existing assigned roles
    local tankCount, healCount, dpsCount = 0, 0, 0
    for _, m in ipairs(currentMembers) do
        if m.role == "TANK" then tankCount = tankCount + 1
        elseif m.role == "HEALER" or m.role == "HEAL" then healCount = healCount + 1
        elseif m.role == "DPS" then dpsCount = dpsCount + 1 end
    end

    -- Check if any accepted applicants have a known role
    -- If DPS is already capped (>= 3 DPS), do NOT auto-assign DPS to a hybrid; prompt leader!
    if targetListing and targetListing.applicants then
        for _, m in ipairs(currentMembers) do
            if not m.role and targetListing.applicants[m.name] then
                local appRole = targetListing.applicants[m.name].role
                local uClass = string.upper(m.class or "WARRIOR")
                local isHybrid = (uClass == "WARRIOR" or uClass == "PALADIN" or uClass == "DRUID" or uClass == "SHAMAN" or uClass == "PRIEST")
                if isHybrid and (dpsCount >= 3 or (appRole == "DPS" and not targetListing.needDPS)) then
                    m.role = nil
                else
                    m.role = appRole
                    if m.role == "DPS" then dpsCount = dpsCount + 1 end
                end
            end
        end
    end

    -- Role Assist for Party Leader: if a new hybrid joins without a role (or has DPS while DPS is full), prompt the leader
    local isLocalLeader = UnitIsGroupLeader("player") or (targetLeaderKey and GLF:IsSamePlayer(targetLeaderKey, myName))
    if isLocalLeader and targetListing then
        for _, m in ipairs(currentMembers) do
            local uClass = string.upper(m.class or "WARRIOR")
            local isHybrid = (uClass == "WARRIOR" or uClass == "PALADIN" or uClass == "DRUID" or uClass == "SHAMAN" or uClass == "PRIEST")
            if not m.role or (isHybrid and m.role == "DPS" and dpsCount > 3) then
                if not isHybrid then
                    m.role = "DPS"
                else
                    self._promptedHybrids = self._promptedHybrids or {}
                    if not self._promptedHybrids[m.name] then
                        self._promptedHybrids[m.name] = true
                        GLF:Emit("GLF_LFG_PROMPT_MEMBER_ROLE", {
                            name = m.name,
                            class = m.class,
                        })
                    end
                end
            end
        end
    end

    -- If we previously tracked an active listing whose leader is NO LONGER in our party,
    -- that listing is orphaned (the leader left or parted ways) -> remove it!
    if self._activeListingKey and (not targetListing or not GLF:IsSamePlayer(self._activeListingKey, targetLeaderKey)) then
        local oldKey = self._activeListingKey
        self:RemoveGroupListing(oldKey, true)
        self._activeListingKey = nil
    end

    if not targetListing then return end
    self._activeListingKey = targetLeaderKey

    -- Auto-Route GPS to Dungeon Entrance when joining a Guild Ledger LFG Dungeon/Raid group (once per group+dungeon)
    if targetListing.dungeonKey and targetListing.dungeonKey ~= "" and targetListing.mode ~= "PVP" then
        local inInst = IsInInstance and select(1, IsInInstance())
        local autoRouteKey = tostring(targetLeaderKey) .. ":" .. tostring(targetListing.dungeonKey)
        if not inInst and self._lastAutoRoutedGroupKey ~= autoRouteKey then
            self._lastAutoRoutedGroupKey = autoRouteKey
            local router = GLF.Modules and GLF.Modules.MultimodalRouter
            if router and router.RouteToDungeon then
                C_Timer.After(0.5, function()
                    if IsInGroup() and not (IsInInstance and select(1, IsInInstance())) then
                        router:RouteToDungeon(targetListing.dungeonKey)
                    end
                end)
            end
        end
    end

    -- Check if roster changed (count different, or members added/removed)
    local changed = false
    if (targetListing.memberCount or 1) ~= newCount then
        changed = true
    else
        local curMap = {}
        for _, m in ipairs(currentMembers) do curMap[m.name] = true end
        for _, m in ipairs(targetListing.members or {}) do
            if not curMap[m.name] then
                changed = true
                break
            end
        end
        if not changed then
            local oldMap = {}
            for _, m in ipairs(targetListing.members or {}) do oldMap[m.name] = true end
            for _, m in ipairs(currentMembers) do
                if not oldMap[m.name] then
                    changed = true
                    break
                end
            end
        end
    end

    if changed then
        targetListing.memberCount = newCount
        targetListing.members = currentMembers
        targetListing.updatedAt = GetServerTime()

        -- Automatically recalculate needed roles based on current party composition
        self:RecalculateNeededRoles(targetListing)

        self:BroadcastGroupListing(targetListing, nil, nil, true)
        GLF:Emit("GLF_LFG_UPDATED")
        GLF:Debug(string.format("LFG: Updated group roster for listing '%s' (%d/5 members).", tostring(targetLeaderKey), newCount))
    end
end

function LFGManager:Init()
    local function DebouncedRosterUpdate()
        if self.pendingRosterUpdate then return end
        self.pendingRosterUpdate = true
        C_Timer.After(0.35, function()
            self.pendingRosterUpdate = false
            self:OnGroupRosterUpdate()
        end)
    end

    GLF:RegisterGameEvent("GROUP_ROSTER_UPDATE", DebouncedRosterUpdate)
    GLF:RegisterGameEvent("PARTY_LEADER_CHANGED", DebouncedRosterUpdate)
    GLF:RegisterGameEvent("PLAYER_ENTERING_WORLD", DebouncedRosterUpdate)

    -- Silent Keep-Alive Heartbeat (every 10 min): prevents the local player's own active LFG listing
    -- from expiring at the 30-minute TTL while they are still online / flying / traveling to the dungeon.
    if C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(600, function()
            self:RefreshMyListingKeepAlive()
        end)
    end
end

function LFGManager:RefreshMyListingKeepAlive()
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.lfg then return end
    local myName = CanonicalMemberName(GLF:GetPlayerShortName())
    local now = GetServerTime()
    local ttl = (GLF.Config and GLF.Config.LFG_TTL_SECONDS) or 1800

    if gdb.lfg.groups then
        for k, g in pairs(gdb.lfg.groups) do
            if g and (GLF:IsSamePlayer(k, myName) or GLF:IsSamePlayer(g.leader, myName)) then
                if (now - (g.updatedAt or 0)) <= ttl then
                    g.updatedAt = now
                    if self.BroadcastGroupListing then
                        self:BroadcastGroupListing(g, nil, nil, true)
                    end
                end
            end
        end
    end

    if gdb.lfg.pvpGroups then
        for k, g in pairs(gdb.lfg.pvpGroups) do
            if g and (GLF:IsSamePlayer(k, myName) or GLF:IsSamePlayer(g.leader, myName)) then
                if (now - (g.updatedAt or 0)) <= ttl then
                    g.updatedAt = now
                end
            end
        end
    end

    if gdb.lfg.soloQueue then
        for k, s in pairs(gdb.lfg.soloQueue) do
            if s and (GLF:IsSamePlayer(k, myName) or GLF:IsSamePlayer(s.player, myName)) then
                if (now - (s.updatedAt or 0)) <= ttl then
                    s.updatedAt = now
                end
            end
        end
    end
end
