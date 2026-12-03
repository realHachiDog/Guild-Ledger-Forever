-- ============================================================================
-- Guild Ledger: Forever - Core/Config.lua
-- Automatic Guild Master & Officer Permission Detection (WoW: Forever 16001)
-- ============================================================================

local _, GLF = ...

GLF.Config = {
    ADDON_PREFIX = "GLF16",
    ADDON_PREFIX_V2 = "GLF2",
    DUAL_STACK_LEGACY_SEND = true,    -- Sunset switch: set false in v1.8/v1.9 to stop sending GLF16 legacy copies
    MAX_LEDGER_HISTORY = 1500,        -- Maximum deduplicated bank transactions stored per guild
    LFG_TTL_SECONDS = 1800,           -- 30 minutes expiration for active dungeon listings
    LFG_ANNOUNCE_COOLDOWN = 90,       -- Minimum seconds between Guild Chat LFG announcements
    SYNC_INTERVAL_SECONDS = 180,      -- Lightweight gossip heartbeat every 3 minutes (zero lag)
    WHISPER_FALLBACK_TIMEOUT = 12,    -- Seconds before falling back to officer WHISPER if GUILD drops
}

-- ============================================================================
-- Centralized Guild Rank Permission Engine (WoW Server Flags via 1-based API)
-- Zero keyword heuristics, 100% language-independent permission caching
-- ============================================================================
local rankPermissionCache = nil

function GLF:RebuildRankPermissionCache()
    if not IsInGuild() then
        rankPermissionCache = {}
        return rankPermissionCache
    end

    local numRanks = (GuildControlGetNumRanks and GuildControlGetNumRanks()) or 0
    local cache = {}

    -- Rank 0 is ALWAYS Guild Master
    cache[0] = {
        isGM = true,
        isOfficer = true,
        canInvite = true,
        rankIndex = 0,
    }

    if numRanks > 0 then
        for r = 1, numRanks do
            local rIdx = r - 1
            if rIdx == 0 then
                cache[0] = {
                    isGM = true,
                    isOfficer = true,
                    canInvite = true,
                    rankIndex = 0,
                }
            else
                local flags = nil
                if C_GuildInfo and C_GuildInfo.GuildControlGetRankFlags then
                    flags = { C_GuildInfo.GuildControlGetRankFlags(rIdx) }
                elseif GuildControlSetRank and GuildControlGetRankFlags then
                    pcall(function()
                        GuildControlSetRank(r)
                        flags = { GuildControlGetRankFlags() }
                    end)
                end

                flags = flags or {}
                -- WoW 1-based Rank Flags:
                -- Flag 4:  Officer Chat Speak -> OFFICER
                -- Flag 5:  Promote            -> OFFICER
                -- Flag 6:  Demote             -> OFFICER
                -- Flag 7:  Invite Member      -> canInvite = true (does NOT grant Officer on its own)
                -- Flag 8:  Remove Member      -> OFFICER
                -- Flag 11: View Officer Note  -> EXCLUDED (read-only, does NOT grant Officer)
                -- Flag 12: Edit Officer Note  -> OFFICER
                -- Flag 13: Modify Guild Info  -> OFFICER
                local isOfficer = (flags[4] == true or flags[5] == true or flags[6] == true or flags[8] == true or flags[12] == true or flags[13] == true)
                local canInvite = (flags[7] == true)

                cache[rIdx] = {
                    isGM = false,
                    isOfficer = isOfficer and true or false,
                    canInvite = canInvite and true or false,
                    rankIndex = rIdx,
                }
            end
        end
    end

    rankPermissionCache = cache
    return rankPermissionCache
end

function GLF:GetRankPermissions(rankIndex)
    rankIndex = tonumber(rankIndex) or 99
    if not rankPermissionCache then
        self:RebuildRankPermissionCache()
    end

    if rankPermissionCache and rankPermissionCache[rankIndex] then
        return rankPermissionCache[rankIndex]
    end

    -- Cold Login Fallback:
    -- If guild rank flags haven't arrived from server yet (numRanks == 0):
    -- Rank 0 is always GM. All other ranks fallback safely to member until GUILD_RANKS_UPDATE arrives.
    if rankIndex == 0 then
        return { isGM = true, isOfficer = true, canInvite = true, rankIndex = 0 }
    end

    return { isGM = false, isOfficer = false, canInvite = false, rankIndex = rankIndex }
end

-- Public release version currently available on CurseForge (used to prevent dev builds from false-alerting members)
GLF.PUBLIC_STABLE_VERSION = "1.7.6"

-- Master Developer Whitelist (Enforces server-assigned Character GUID verification)
-- Master Developers possess full administrative permissions (Guild Master role) regardless of in-game guild rank.
GLF.MASTER_DEVELOPER_GUIDS = {
    ["Player-6855-0066C788"] = true,
}

function GLF:IsMasterDeveloper(guid)
    if not guid or guid == "" then
        guid = UnitGUID("player")
    end
    if guid and self.MASTER_DEVELOPER_GUIDS[guid] then
        return true
    end
    return false
end

function GLF:IsDeveloperName(name)
    if not name or name == "" then return false end
    local clean = string.lower(self:ShortName(name))
    if self:IsSamePlayer(clean, self:GetPlayerShortName()) and self:IsMasterDeveloper() then
        return true
    end
    return false
end

-- Returns the player's specific Guild Role: "GM", "OFFICER", or "MEMBER", plus rank title and isDev flag
-- Determined strictly via server permissions (IsMasterDeveloper, direct client APIs, and Central Rank Permission Cache)
function GLF:GetPlayerGuildRole()
    local guildName, rankName, rankIndex = GetGuildInfo("player")
    rankName = rankName or "Member"
    rankIndex = tonumber(rankIndex) or 99

    -- 0. Master Developer override (Server-verified Character GUID)
    if self:IsMasterDeveloper() then
        return "GM", rankName, true
    end

    if not IsInGuild() then
        return "GM", "Local Guild Master", false
    end

    -- 1. Direct Guild Master check (rankIndex 0 or IsGuildLeader)
    if (IsGuildLeader and IsGuildLeader()) or rankIndex == 0 then
        return "GM", rankName, false
    end

    -- 2. Direct client API check for local player (CanEditOfficerNote, CanGuildRemove, CanGuildPromote, CanGuildDemote)
    if (CanEditOfficerNote and CanEditOfficerNote())
        or (CanGuildRemove and CanGuildRemove())
        or (CanGuildPromote and CanGuildPromote())
        or (CanGuildDemote and CanGuildDemote()) then
        return "OFFICER", rankName, false
    end

    -- 3. Centralized Rank Permission Cache lookup
    local perms = self:GetRankPermissions(rankIndex)
    if perms and perms.isOfficer then
        return "OFFICER", rankName, false
    end

    return "MEMBER", rankName, false
end

-- Returns true if the player is currently inside an instance (Dungeon, Raid, Battleground, Arena)
-- Used to automatically suppress non-essential recruiting & assist toasts during combat.
function GLF:IsPlayerInInstance()
    if IsInInstance then
        local inInstance, instanceType = IsInInstance()
        if inInstance and instanceType and instanceType ~= "none" then
            return true, instanceType
        end
    end
    return false, nil
end

function GLF:IsPlayerGuildMaster()
    local role = self:GetPlayerGuildRole()
    return role == "GM"
end

-- Determines if the current player has Officer or Guild Master rights to post
-- Donate Campaigns, Official Raids, or Manual Ledger Adjustments.
function GLF:IsPlayerOfficerOrGM()
    local role = self:GetPlayerGuildRole()
    return (role == "GM" or role == "OFFICER")
end

-- Checks if the player has guild invite privileges in the current guild
function GLF:CanPlayerInviteToGuild()
    if not IsInGuild() then return false end
    if CanGuildInvite and type(CanGuildInvite) == "function" then
        local ok, can = pcall(CanGuildInvite)
        if ok and can then return true end
    end
    local _, _, rankIndex = GetGuildInfo("player")
    local perms = self:GetRankPermissions(rankIndex)
    return perms.canInvite or perms.isGM
end

-- Scans current online guild members who have genuine invite privileges (used for REDIRECT)
function GLF:GetOnlineGuildInviters(maxCount)
    maxCount = maxCount or 5
    if not IsInGuild() then return {} end

    local myShort = self:GetPlayerShortName()
    local numMembers = (GetNumGuildMembers and GetNumGuildMembers()) or 0
    local result = {}

    for i = 1, numMembers do
        local name, rank, rankIndex, level, class, zone, note, officernote, online = GetGuildRosterInfo(i)
        if name and (online == true or online == 1) then
            local short = self:ShortName(name)
            if not self:IsSamePlayer(short, myShort) then
                local rIdx = tonumber(rankIndex) or 99
                local perms = self:GetRankPermissions(rIdx)
                if perms and perms.canInvite then
                    table.insert(result, short)
                    if #result >= maxCount then
                        break
                    end
                end
            end
        end
    end

    return result
end

-- Checks if another guild member (from roster) is an Officer or GM based on rankIndex & central permission cache
function GLF:IsMemberOfficerByRank(rankIndex)
    local perms = self:GetRankPermissions(rankIndex)
    return perms.isOfficer or perms.isGM
end

-- Verifies whether a guild member (e.g. the SENDER of a sync packet) is an Officer or GM according to the guild roster.
-- Used to reject forged Officer-only packets (Campaigns, Raid Events, Manual Ledger entries) from regular members.
function GLF:IsNameOfficerOrGM(name)
    if not name or name == "" then return false end
    if not IsInGuild() then return true end
    if self:IsSamePlayer(name, self:GetPlayerShortName()) then
        return self:IsPlayerOfficerOrGM()
    end
    local rosterMap = self:GetAllGuildRosterMap()
    local r = rosterMap[self:ShortName(name)]
    if not r then
        for _, info in pairs(rosterMap) do
            if info.name and self:IsSamePlayer(info.name, name) then
                r = info
                break
            end
        end
    end
    if not r then return false end
    return self:IsMemberOfficerByRank(r.rankIndex)
end

-- Resolves any player's guild role: "GM", "OFFICER", or "MEMBER" via Central Permission Cache
function GLF:GetMemberGuildRole(name)
    if not name or name == "" then return "MEMBER" end
    if self:IsSamePlayer(name, self:GetPlayerShortName()) then
        local myRole = self:GetPlayerGuildRole()
        return myRole or "MEMBER"
    end
    if not IsInGuild() then return "MEMBER" end

    local rosterMap = self:GetAllGuildRosterMap()
    local r = rosterMap[self:ShortName(name)]
    if not r then
        for _, info in pairs(rosterMap) do
            if info.name and self:IsSamePlayer(info.name, name) then
                r = info
                break
            end
        end
    end
    if not r then return "MEMBER" end

    local rIdx = tonumber(r.rankIndex) or 99
    local perms = self:GetRankPermissions(rIdx)
    if perms.isGM then
        return "GM"
    elseif perms.isOfficer then
        return "OFFICER"
    else
        return "MEMBER"
    end
end

-- ============================================================================
-- Customizable Guild Rank Chat Badges (PvP Military Crests & Titles)
-- Catalog extracted from official WoW PvP Military Achievement Icons
-- Default progression: Rank 0 (GM) = a_15, descending down to a_01.
-- ============================================================================
GLF.PVP_BADGE_OPTIONS = {
    -- Alliance Military Crests (Rank 15 down to 1)
    { value = "achievement_pvp_a_15", name = "Grand Marshal Crest (a_15)" },
    { value = "achievement_pvp_a_14", name = "Grand Marshal (a_14)" },
    { value = "achievement_pvp_a_13", name = "Field Marshal (a_13)" },
    { value = "achievement_pvp_a_12", name = "Marshal (a_12)" },
    { value = "achievement_pvp_a_11", name = "Commander (a_11)" },
    { value = "achievement_pvp_a_10", name = "Lt. Commander (a_10)" },
    { value = "achievement_pvp_a_09", name = "Knight-Champion (a_09)" },
    { value = "achievement_pvp_a_08", name = "Knight-Captain (a_08)" },
    { value = "achievement_pvp_a_07", name = "Knight-Lieutenant (a_07)" },
    { value = "achievement_pvp_a_06", name = "Knight (a_06)" },
    { value = "achievement_pvp_a_05", name = "Sergeant Major (a_05)" },
    { value = "achievement_pvp_a_04", name = "Master Sergeant (a_04)" },
    { value = "achievement_pvp_a_03", name = "Sergeant (a_03)" },
    { value = "achievement_pvp_a_02", name = "Corporal (a_02)" },
    { value = "achievement_pvp_a_01", name = "Private (a_01)" },

    -- Horde Military Crests (Rank 15 down to 1)
    { value = "achievement_pvp_h_15", name = "High Warlord Crest (h_15)" },
    { value = "achievement_pvp_h_14", name = "High Warlord (h_14)" },
    { value = "achievement_pvp_h_13", name = "General (h_13)" },
    { value = "achievement_pvp_h_12", name = "Warlord (h_12)" },
    { value = "achievement_pvp_h_11", name = "Lt. General (h_11)" },
    { value = "achievement_pvp_h_10", name = "Champion (h_10)" },
    { value = "achievement_pvp_h_09", name = "Centurion (h_09)" },
    { value = "achievement_pvp_h_08", name = "Legionnaire (h_08)" },
    { value = "achievement_pvp_h_07", name = "Blood Guard (h_07)" },
    { value = "achievement_pvp_h_06", name = "Stone Guard (h_06)" },
    { value = "achievement_pvp_h_05", name = "First Sergeant (h_05)" },
    { value = "achievement_pvp_h_04", name = "Senior Sergeant (h_04)" },
    { value = "achievement_pvp_h_03", name = "Sergeant (h_03)" },
    { value = "achievement_pvp_h_02", name = "Grunt (h_02)" },
    { value = "achievement_pvp_h_01", name = "Scout (h_01)" },

    -- Arena & Battleground Crests
    { value = "achievement_pvp_o_05", name = "Gladiator Crest" },
    { value = "achievement_pvp_o_04", name = "Duelist Crest" },
    { value = "achievement_pvp_o_03", name = "Rival Crest" },
    { value = "achievement_pvp_o_02", name = "Challenger Crest" },
    { value = "achievement_pvp_o_01", name = "Competitor Crest" },
    { value = "achievement_pvp_win_wsg", name = "Warsong Flag" },
    { value = "achievement_pvp_win_ab",  name = "Arathi Flag" },
    { value = "achievement_pvp_win_av",  name = "Alterac Horn" },
    { value = "NONE",                   name = "(No Badge)" },
}

-- Scans all guild ranks dynamically (via GuildControl or Guild Roster fallback)
function GLF:GetGuildRanksList()
    local ranks = {}
    if not IsInGuild() then
        return {
            { index = 0, name = "Guild Master" },
            { index = 1, name = "Officer" },
            { index = 2, name = "Veteran" },
            { index = 3, name = "Member" },
            { index = 4, name = "Initiate" },
        }
    end

    local numRanks = (GuildControlGetNumRanks and GuildControlGetNumRanks()) or 0
    if numRanks > 0 then
        for i = 1, numRanks do
            local rName = (GuildControlGetRankName and GuildControlGetRankName(i)) or ("Rank " .. i)
            table.insert(ranks, { index = i - 1, name = rName })
        end
        return ranks
    end

    local seen = {}
    local rosterMap = self:GetAllGuildRosterMap()
    for _, m in pairs(rosterMap) do
        local rIdx = tonumber(m.rankIndex)
        if rIdx and not seen[rIdx] then
            seen[rIdx] = m.rankName or ("Rank " .. (rIdx + 1))
        end
    end

    for rIdx = 0, 9 do
        if seen[rIdx] then
            table.insert(ranks, { index = rIdx, name = seen[rIdx] })
        end
    end

    if #ranks == 0 then
        ranks = {
            { index = 0, name = "Guild Master" },
            { index = 1, name = "Officer" },
            { index = 2, name = "Member" },
        }
    end

    return ranks
end

-- Default descending progression: Rank 0 = a_15, Rank 1 = a_14, Rank 2 = a_13 ... down to a_01
function GLF:GetDefaultBadgeForRank(rankIndex)
    rankIndex = tonumber(rankIndex) or 0
    local num = math.max(1, 15 - rankIndex)
    return string.format("achievement_pvp_a_%02d", num)
end

function GLF:GetRankBadgeName(rankIndex)
    rankIndex = tonumber(rankIndex) or 0
    local gdb = self:GetGuildDB()
    if gdb and gdb.settings and gdb.settings.rankBadges and gdb.settings.rankBadges[rankIndex] then
        local custom = gdb.settings.rankBadges[rankIndex]
        if custom and custom ~= "" then
            return custom
        end
    end
    return self:GetDefaultBadgeForRank(rankIndex)
end

function GLF:GetRankBadgeTexture(rankIndex)
    local badgeName = self:GetRankBadgeName(rankIndex)
    if badgeName == "NONE" or badgeName == "" or not badgeName then
        return nil
    end
    return "Interface\\Icons\\" .. badgeName
end

function GLF:GetMemberGuildRankIndex(name)
    if not name or name == "" then return 99 end
    if self:IsSamePlayer(name, self:GetPlayerShortName()) then
        local _, _, rIdx = GetGuildInfo("player")
        return tonumber(rIdx) or 0
    end
    local rosterMap = self:GetAllGuildRosterMap()
    local cleanShort = self:ShortName(name)
    local r = rosterMap[cleanShort]
    if not r and self.RosterLowerIndex then
        r = self.RosterLowerIndex[string.lower(cleanShort)]
    end
    return (r and tonumber(r.rankIndex)) or 99
end

function GLF:SetRankBadge(rankIndex, iconName)
    if not (self:IsPlayerGuildMaster() or self:IsMasterDeveloper()) then
        self:Print("|cffF56565Only the Guild Master can modify guild rank badges.|r")
        return
    end
    rankIndex = tonumber(rankIndex) or 0
    local gdb = self:GetGuildDB()
    if not gdb then return end
    gdb.settings = gdb.settings or {}
    gdb.settings.rankBadges = gdb.settings.rankBadges or {}
    gdb.settings.rankBadges[rankIndex] = iconName
    gdb.settings.rankBadgesRev = (gdb.settings.rankBadgesRev or 0) + 1

    self:RebuildChatBadgeCache()

    if self.SyncEngine and self.SyncEngine.BroadcastRankBadges then
        self.SyncEngine:BroadcastRankBadges()
    end
end

function GLF:ResetRankBadgesToDefault()
    if not (self:IsPlayerGuildMaster() or self:IsMasterDeveloper()) then
        self:Print("|cffF56565Only the Guild Master can modify guild rank badges.|r")
        return
    end
    local gdb = self:GetGuildDB()
    if not gdb then return end
    gdb.settings = gdb.settings or {}
    gdb.settings.rankBadges = {}
    gdb.settings.rankBadgesRev = (gdb.settings.rankBadgesRev or 0) + 1

    self:RebuildChatBadgeCache()

    if self.SyncEngine and self.SyncEngine.BroadcastRankBadges then
        self.SyncEngine:BroadcastRankBadges()
    end
end

-- Returns the rank-based chat badge texture for addon users:
-- Developer:    inv_misc_summerfest_brazierblue (Blue Flame brazier)
-- Guild Ranks:  Custom GM-assigned badge or descending default PvP crest (a_15 down to a_01)
function GLF:GetChatBadgeTexture(name)
    if self:IsDeveloperName(name) then
        return "Interface\\Icons\\inv_misc_summerfest_brazierblue"
    end
    local rIdx = self:GetMemberGuildRankIndex(name)
    return self:GetRankBadgeTexture(rIdx)
end

-- ============================================================================
-- High-Performance Chat Badge Cache (O(1) Hash Table Lookup)
-- Caches pre-formatted texture strings so chat processing NEVER loops over
-- the guild roster on incoming chat messages!
-- ============================================================================
GLF.BADGE_DEV = "|TInterface\\Icons\\inv_misc_summerfest_brazierblue:14:14:0:0|t "

GLF.chatBadgeCache = {}

function GLF:ComputeChatBadge(name)
    -- Chat badges are strictly reserved for players who ACTUALLY run the addon in the active session!
    -- If a member deleted or disabled the addon, they have no active session, so no badge is displayed.
    if not self:IsAddonUser(name, true) then return nil end
    if self:IsDeveloperName(name) then
        return self.BADGE_DEV
    end
    local rIdx = self:GetMemberGuildRankIndex(name)
    local tex = self:GetRankBadgeTexture(rIdx)
    if not tex then return nil end
    return string.format("|T%s:14:14:0:0|t ", tex)
end

function GLF:GetCachedChatBadge(name)
    if not name or name == "" then return nil end
    local cleanName = self:ShortName(name)
    local cached = self.chatBadgeCache[cleanName]
    if cached ~= nil then
        return cached or nil
    end

    -- First encounter: compute and store (stores formatted string or false)
    local badge = self:ComputeChatBadge(cleanName)
    self.chatBadgeCache[cleanName] = badge or false
    return badge
end

function GLF:RefreshPlayerChatBadge(name)
    if not name or name == "" then return end
    local cleanName = self:ShortName(name)
    local cName = self.CanonicalMemberName and self:CanonicalMemberName(cleanName) or cleanName
    local badge = self:ComputeChatBadge(cleanName) or self:ComputeChatBadge(cName)
    self.chatBadgeCache[cleanName] = badge or false
    self.chatBadgeCache[cName] = badge or false
end

function GLF:RebuildChatBadgeCache()
    -- Fully Lazy O(1) Cache: wipe cache and prime only the local player.
    -- Other members are computed on-demand only when they actually speak in chat!
    self.chatBadgeCache = {}
    local myShort = self:GetPlayerShortName()
    if myShort then
        self:RefreshPlayerChatBadge(myShort)
    end
end

-- Roster and presence cache storage for 1000-member guild performance
local cachedOnlineMembers = nil
local cachedOnlineLookup = {}
local cachedOnlineTimestamp = 0
local cachedRosterMap = nil
local cachedRosterTimestamp = 0

function GLF:InvalidateRosterCaches()
    cachedOnlineTimestamp = 0
    cachedRosterTimestamp = 0
    cachedOnlineMembers = nil
    cachedRosterMap = nil
    self:Emit("GLF_ALTS_UPDATED")
end

-- Standard tooltip text for disabled Officer-only buttons
GLF.OFFICER_ONLY_REASON = "Only Officers and the Guild Master can use this action."

function GLF:GetOnlineGuildMembers(forceRefresh)
    local now = GetTime()
    if not forceRefresh and cachedOnlineMembers and (now - cachedOnlineTimestamp) < 60 then
        return cachedOnlineMembers
    end

    local members = {}
    cachedOnlineLookup = {}
    if not IsInGuild() then
        local myName = self:GetPlayerShortName()
        local _, myClass = UnitClass("player")
        table.insert(members, {
            name = myName,
            class = myClass or "WARRIOR",
            level = UnitLevel("player") or 60,
            rankIndex = 0,
            rankName = "Guild Master",
            isGM = true,
            isOfficer = true,
            online = true,
        })
        cachedOnlineLookup[string.lower(myName)] = true
        cachedOnlineMembers = members
        cachedOnlineTimestamp = now
        return members
    end

    local numTotal = GetNumGuildMembers() or 0
    for i = 1, numTotal do
        local name, rankName, rankIndex, level, _, zone, note, officerNote, isOnline, status, classFileName = GetGuildRosterInfo(i)
        if name and isOnline then
            local shortName = self:ShortName(name)
            local rIdx = tonumber(rankIndex) or 99
            cachedOnlineLookup[string.lower(shortName)] = true
            cachedOnlineLookup[string.lower(name)] = true
            table.insert(members, {
                name = shortName,
                fullName = name,
                rankName = rankName or "Member",
                rankIndex = rIdx,
                level = level or 1,
                zone = zone or "Unknown",
                note = note or "",
                officerNote = officerNote or "",
                online = true,
                class = classFileName or "PRIEST",
                isGM = (rIdx == 0),
                isOfficer = self:IsMemberOfficerByRank(rIdx),
            })
        end
    end

    if numTotal > 0 then
        cachedOnlineMembers = members
        cachedOnlineTimestamp = now
    end
    return members
end

-- Fast presence check to prevent sending whispers or invites to offline guild members (O(1) Hash Table Lookup)
function GLF:IsPlayerOnline(targetName)
    if not targetName or targetName == "" then return false end
    local clean = string.lower(self:ShortName(targetName))
    local myName = string.lower(self:GetPlayerShortName())
    if clean == myName or self:IsSamePlayer(clean, myName) then return true end

    -- Active unit presence (party / raid / target / focus)
    if (UnitExists and UnitExists(targetName)) or (UnitIsConnected and UnitIsConnected(targetName)) then
        return true
    end

    -- Known active addon peer in current session (O(1) lookup with case-insensitive and canonical name check)
    if self.addonUsers then
        local rawShort = self:ShortName(targetName)
        local canon = self.CanonicalMemberName and self:CanonicalMemberName(rawShort)
        if self.addonUsers[clean] or self.addonUsers[targetName] or self.addonUsers[rawShort] or (canon and (self.addonUsers[canon] or self.addonUsers[string.lower(canon)])) then
            return true
        end
    end

    -- Friends list presence
    local numFriends = (GetNumFriends and GetNumFriends()) or 0
    for fi = 1, numFriends do
        local fName, _, _, _, fConnected = GetFriendInfo(fi)
        if fName and self:IsSamePlayer(fName, targetName) then
            return fConnected and true or false
        end
    end

    if not IsInGuild() then
        -- Character is not in a guild: only return true if presence is verified above
        return false
    end

    local members = self:GetOnlineGuildMembers()
    if not members or #members == 0 then
        return false
    end

    if cachedOnlineLookup[clean] or cachedOnlineLookup[string.lower(targetName)] then
        return true
    end

    local first = string.match(clean, "^([^%s%-]+)")
    if first and cachedOnlineLookup[first] then
        return true
    end

    return false
end

-- Returns a cached O(1) lookup table of all Guild Members (both online & offline) for 1000-member guilds.
-- Also tracks ambiguous first names so two different players with the same first name are never merged!
function GLF:GetAllGuildRosterMap(forceRefresh)
    local now = GetTime()
    if not forceRefresh and cachedRosterMap and (now - cachedRosterTimestamp) < 60 then
        return cachedRosterMap
    end

    local roster = {}
    local lowerLookup = {}
    local firstNameCounts = {}
    local firstNameOwner = {}
    self.RosterShortToFull = {}
    self.AmbiguousFirstNames = {}

    if not IsInGuild() then
        local myName = self:GetPlayerShortName()
        local _, myClass = UnitClass("player")
        local info = {
            name = myName,
            class = myClass or "WARRIOR",
            level = UnitLevel("player") or 1,
            rankName = "Unguilded",
            rankIndex = 99,
            online = true,
        }
        roster[myName] = info
        lowerLookup[string.lower(myName)] = info
        self.RosterLowerIndex = lowerLookup
        cachedRosterMap = roster
        cachedRosterTimestamp = now
        return roster
    end

    local numTotal = GetNumGuildMembers() or 0
    for i = 1, numTotal do
        local name, rankName, rankIndex, level, _, zone, note, officerNote, isOnline, _, classFileName = GetGuildRosterInfo(i)
        if name then
            local cleanFullName = self:ShortName(name)
            local lowerFull = string.lower(cleanFullName)
            local firstNameOnly = string.match(cleanFullName, "^([^%s%-]+)")
            local localhyphenConverted = string.gsub(cleanFullName, "%-", " ")
            local lowerHyphen = string.lower(localhyphenConverted)

            self.RosterShortToFull[lowerFull] = cleanFullName
            self.RosterShortToFull[lowerHyphen] = cleanFullName

            if firstNameOnly then
                local lowFirst = string.lower(firstNameOnly)
                firstNameCounts[lowFirst] = (firstNameCounts[lowFirst] or 0) + 1
                firstNameOwner[lowFirst] = cleanFullName
            end

            local memberObj = {
                name = cleanFullName,
                rawRosterName = name,
                rankName = rankName or "Member",
                rankIndex = rankIndex or 99,
                level = level or 1,
                zone = zone or "",
                note = note or "",
                officerNote = officerNote or "",
                online = isOnline and true or false,
                class = classFileName or "PRIEST",
            }

            roster[cleanFullName] = memberObj
            roster[localhyphenConverted] = memberObj
            lowerLookup[lowerFull] = memberObj
            lowerLookup[lowerHyphen] = memberObj
        end
    end

    -- Alias standalone first names to full character names (First + Surname) ONLY if UNIQUE (count == 1)
    for lowFirst, count in pairs(firstNameCounts) do
        if count == 1 then
            local ownerFull = firstNameOwner[lowFirst]
            if ownerFull then
                self.RosterShortToFull[lowFirst] = ownerFull
                local memberObj = roster[ownerFull]
                if memberObj then
                    lowerLookup[lowFirst] = memberObj
                    local firstCap = string.match(ownerFull, "^([^%s%-]+)")
                    if firstCap and not roster[firstCap] then
                        roster[firstCap] = memberObj
                    end
                end
            end
        else
            -- Ambiguous! Multiple guild members share this first name (e.g. "Thorin" -> Thorin Thunderhelm vs Thorin Stormhand)
            self.AmbiguousFirstNames[lowFirst] = true
            self.RosterShortToFull[lowFirst] = nil
            lowerLookup[lowFirst] = nil
        end
    end

    self.RosterLowerIndex = lowerLookup
    if numTotal > 0 then
        cachedRosterMap = roster
        cachedRosterTimestamp = now

        -- Persist invite-capable members to accountGuilds so unguilded alts can request invites
        self:UpdateAccountGuildInviters(roster)
    end
    return roster
end

-- ============================================================================
-- Cache Genuine WoW Guild Inviters per Ruleset / Guild for Unguilded Alts
-- ============================================================================
function GLF:UpdateAccountGuildInviters(roster)
    if not IsInGuild() then return end
    local gName = GetGuildInfo("player")
    local realm = GetRealmName() or "Forever"
    if not realm or realm == "" or realm == "Unknown" then return end
    if not gName or gName == "" or gName == "Pending-LocalGuild" or gName == "Solo-LocalGuild" then return end

    local gKey = gName .. "-" .. realm
    self.db = self.db or {}
    self.db.accountGuilds = self.db.accountGuilds or {}

    local myFaction = (UnitFactionGroup and UnitFactionGroup("player")) or "Alliance"
    local ag = self.db.accountGuilds[gKey]
    if not ag then
        ag = {
            guildName = gName,
            realm = realm,
            faction = myFaction,
            mainName = nil,
            inviters = {},
        }
        self.db.accountGuilds[gKey] = ag
    else
        if myFaction and not ag.faction then
            ag.faction = myFaction
        end
    end

    ag.guildName = gName
    ag.realm = realm
    ag.faction = ag.faction or myFaction
    ag.inviters = ag.inviters or {}

    -- Link Main if already known for this guild
    local currentGuildKey = self:GetGuildKey()
    if self.db.accountMain then
        ag.mainName = self.db.accountMain[gKey] or self.db.accountMain[currentGuildKey] or ag.mainName
    end

    local myUnitName = UnitName("player")
    local myShort = self:GetPlayerShortName()
    local newInviters = {}

roster = roster or cachedRosterMap or {}
    for _, memberObj in pairs(roster) do
        local fullName = memberObj and memberObj.name
        if fullName and fullName ~= "" then
            local short = self:ShortName(fullName)
            if not newInviters[short] then
                local isSelf = (short == myShort) or (short == myUnitName)
                if not isSelf and self.Modules and self.Modules.AltManager and self.Modules.AltManager.IsMyAccountCharacter then
                    isSelf = self.Modules.AltManager:IsMyAccountCharacter(short)
                end

                if not isSelf then
                    local rIdx = tonumber(memberObj.rankIndex) or 99
                    local perms = self:GetRankPermissions(rIdx)
                    local canInvite = perms and perms.canInvite

                    -- Only genuine WoW invite permissions apply (dev role does not give invite rights)
                    if canInvite then
                        local isOnline = (memberObj.online == true or memberObj.online == 1)
                        local prev = ag.inviters and ag.inviters[short]
                        newInviters[short] = {
                            name = short,
                            rank = memberObj.rankName or "Officer",
                            rankIndex = rIdx,
                            class = memberObj.class or "WARRIOR",
                            level = memberObj.level or 60,
                            isOnline = isOnline,
                            lastOnline = isOnline and GetServerTime() or (prev and prev.lastOnline or 0),
                            lastSeen = GetServerTime(),
                        }
                    end
                end
            end
        end
    end

    if next(newInviters) ~= nil then
        ag.inviters = newInviters
    end

    local gdb = self.GetGuildDB and self:GetGuildDB()
    if gdb then
        gdb.inviteCapableMembers = ag.inviters
    end
end

-- O(1) case-insensitive Guild Member lookup for 1000-member guilds
function GLF:FindGuildMemberInfo(name)
    if not name or name == "" then return nil end
    local roster = self:GetAllGuildRosterMap()
    if roster[name] then return roster[name] end
    local short = self:ShortName(name)
    if roster[short] then return roster[short] end
    if self.RosterLowerIndex then
        return self.RosterLowerIndex[string.lower(short)]
    end
    return nil
end
