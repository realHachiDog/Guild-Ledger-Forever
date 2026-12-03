-- ============================================================================
-- Guild Ledger: Forever - Modules/AltTracker/AltManager.lua
-- Automatic Account-Wide Main/Alt Character Linking, Guild Sync & Directory
-- ============================================================================

local _, GLF = ...

local AltManager = {}
GLF:RegisterModule("AltManager", AltManager)

local HORDE_RACES = {
    Orc = true,
    Troll = true,
    Tauren = true,
    Undead = true,
    Scourge = true,
    BloodElf = true,
    Goblin = true,
}

local ALLIANCE_RACES = {
    Human = true,
    Dwarf = true,
    NightElf = true,
    Gnome = true,
    Draenei = true,
    HighElf = true,
}

-- Ensure the guild DB has an initialized alts table
local function EnsureAltsDB()
    local gdb = GLF:GetGuildDB()
    gdb.alts = gdb.alts or {}
    gdb.alts.altToMain = gdb.alts.altToMain or {}
    gdb.alts.updatedAt = gdb.alts.updatedAt or {}
    gdb.alts.meta = gdb.alts.meta or {}
    return gdb
end

-- Find a canonical character name in a table (case/space tolerant via GLF:IsSamePlayer)
local function FindCanonicalKey(tbl, targetName)
    if not tbl or not targetName or targetName == "" then return nil end
    local stripped = GLF:ShortName(targetName)
    if tbl[stripped] ~= nil then return stripped end
    for k in pairs(tbl) do
        if GLF:IsSamePlayer(k, stripped) then
            return k
        end
    end
    return nil
end

-- Case-insensitive lookup in GLF.db.accountCharacters (and optional guild sub-table)
local function FindAccountCharInfo(altName, guildKey)
    if not (GLF.db and GLF.db.accountCharacters and altName and altName ~= "") then return nil end
    local acct = GLF.db.accountCharacters
    local direct = acct[altName]
    if type(direct) == "table" and direct.name then return direct end
    local canonKey = FindCanonicalKey(acct, altName)
    if canonKey and type(acct[canonKey]) == "table" and acct[canonKey].name then
        return acct[canonKey]
    end
    if guildKey and type(acct[guildKey]) == "table" then
        local gDirect = acct[guildKey][altName]
        if type(gDirect) == "table" then return gDirect end
        local gCanon = FindCanonicalKey(acct[guildKey], altName)
        if gCanon and type(acct[guildKey][gCanon]) == "table" then
            return acct[guildKey][gCanon]
        end
    end
    return nil
end

local isResolvingIdentity = false

-- Global helper on GLF: Returns the Main character name if `name` is an alt, or nil if `name` is already a Main or unlinked
function GLF:GetMainForCharacter(name, includeDiscovered)
    if not name or name == "" then return nil end
    local gdb = EnsureAltsDB()
    local stripped = self:ShortName(name)
    local key = FindCanonicalKey(gdb.alts.altToMain, stripped)
    if key then
        local mainName = gdb.alts.altToMain[key]
        if mainName and mainName ~= "" and not self:IsSamePlayer(mainName, stripped) then
            return mainName
        end
    end

    -- Fallback: intelligent discovery from guild roster notes and ranks
    -- Protected with re-entrancy guard to prevent recursive cycles with ResolveGuildCharacterIdentity
    if includeDiscovered ~= false and not isResolvingIdentity then
        if self.GetAllGuildRosterMap and self.ResolveGuildCharacterIdentity then
            local rosterMap = self:GetAllGuildRosterMap()
            local rInfo = rosterMap and (rosterMap[stripped] or rosterMap[name])
            if rInfo then
                isResolvingIdentity = true
                local note = rInfo.note or rInfo.publicNote
                local ok, id = pcall(self.ResolveGuildCharacterIdentity, self, stripped, rInfo.rankName, rInfo.rankIndex, note, rInfo.officerNote)
                isResolvingIdentity = false
                if ok and id and id.isAlt and id.mainName and not self:IsSamePlayer(id.mainName, stripped) then
                    return id.mainName
                end
            end
        end
    end

    return nil
end

-- Returns the configured Main character for this WoW account in the current guild
function AltManager:GetMyAccountMain()
    local key = GLF:GetGuildKey()
    if GLF.db and GLF.db.accountMain and GLF.db.accountMain[key] and GLF.db.accountMain[key] ~= "" then
        return GLF.db.accountMain[key]
    end
    -- Fallback: check if our current character is mapped to a Main in guild DB, or IS a Main for another alt
    local myName = GLF:GetPlayerShortName()
    local mappedMain = GLF:GetMainForCharacter(myName)
    if mappedMain then
        return mappedMain
    end
    local gdb = EnsureAltsDB()
    for _, mainName in pairs(gdb.alts.altToMain) do
        if GLF:IsSamePlayer(mainName, myName) then
            return mainName
        end
    end
    return nil
end

-- Returns an array of all characters seen on this WoW account in the current guild
function AltManager:GetMyAccountCharacters()
    local key = GLF:GetGuildKey()
    local list = {}
    if GLF.db and GLF.db.accountCharacters and GLF.db.accountCharacters[key] then
        for charName, info in pairs(GLF.db.accountCharacters[key]) do
            table.insert(list, {
                name = charName,
                class = info.class or "WARRIOR",
                level = info.level or 1,
                lastSeen = info.lastSeen or 0,
            })
        end
    end
    table.sort(list, function(a, b)
        if a.level ~= b.level then return a.level > b.level end
        return a.name < b.name
    end)
    return list
end

-- Scans global SavedVariables of other installed addons (AceDB profileKeys, BagBrother/Bagnon,
-- Syndicator, Baganator, DataStore/Altoholic, ElvDB, RXP, Details, etc.) ONCE per session
-- to discover all characters belonging to this player's WoW account that are in the current guild!
local hasCompletedGlobalDiscovery = false

function AltManager:DiscoverAccountCharactersFromGlobalAddons(forceRescan)
    if hasCompletedGlobalDiscovery and not forceRescan then return 0 end
    if not IsInGuild() then return 0 end
    local guildKey = GLF:GetGuildKey()
    if guildKey == "Pending-LocalGuild" or guildKey == "Solo-LocalGuild" then return 0 end

    local rosterMap = GLF:GetAllGuildRosterMap()
    if not rosterMap or not next(rosterMap) then return 0 end
    hasCompletedGlobalDiscovery = true

    GLF.db.accountCharacters = GLF.db.accountCharacters or {}
    GLF.db.accountCharacters[guildKey] = GLF.db.accountCharacters[guildKey] or {}
    local acctChars = GLF.db.accountCharacters[guildKey]

    local candidateNames = {}
    local function AddCandidate(rawKey)
        if type(rawKey) ~= "string" or rawKey == "" then return end
        local beforeRealm = string.match(rawKey, "^(.-)%s+%-%s+.+$") or rawKey
        local short = GLF:ShortName(beforeRealm)
        if short and short ~= "" and short ~= "Unknown" then
            candidateNames[short] = true
        end
    end

    -- 1. Inspect ONLY declared SavedVariables tables of loaded AddOns (typically ~20 tables instead of 50,000 globals in _G!)
    pcall(function()
        local getNum = (C_AddOns and C_AddOns.GetNumAddOns) or GetNumAddOns
        local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
        local totalAddons = getNum and getNum() or 0
        for i = 1, totalAddons do
            local svLine = getMeta and getMeta(i, "SavedVariables")
            if type(svLine) == "string" and svLine ~= "" then
                for varName in string.gmatch(svLine, "[%w_]+") do
                    local v = rawget(_G, varName)
                    if type(v) == "table" then
                        local pk = rawget(v, "profileKeys")
                        if type(pk) == "table" then
                            for charRealmKey in pairs(pk) do
                                AddCandidate(charRealmKey)
                            end
                        end
                        local svChar = rawget(v, "char")
                        if type(svChar) == "table" then
                            for charRealmKey in pairs(svChar) do
                                AddCandidate(charRealmKey)
                            end
                        end
                    end
                end
            end
        end
    end)

    -- 2. Scan Bagnon / BagBrother (`BrotherBags` / `BagBrother`)
    pcall(function()
        local bb = rawget(_G, "BrotherBags") or rawget(_G, "BagBrother")
        if type(bb) == "table" then
            for realmName, realmTbl in pairs(bb) do
                if type(realmTbl) == "table" and realmName ~= "account" then
                    for charName, charData in pairs(realmTbl) do
                        if type(charData) == "table" then
                            AddCandidate(charName)
                        end
                    end
                end
            end
        end
    end)

    -- 3. Scan Baganator / Syndicator (`SYNDICATOR_DATA` / `SYNDICATOR_SUMMARIES`)
    pcall(function()
        local syn = rawget(_G, "SYNDICATOR_DATA")
        if type(syn) == "table" and type(syn.Characters) == "table" then
            for charKey in pairs(syn.Characters) do
                AddCandidate(charKey)
            end
        end
    end)

    -- 4. Scan Altoholic / DataStore (`DataStore_CharactersDB`)
    pcall(function()
        local ds = rawget(_G, "DataStore_CharactersDB")
        if type(ds) == "table" and type(ds.global) == "table" and type(ds.global.Characters) == "table" then
            for fullKey, charData in pairs(ds.global.Characters) do
                if type(charData) == "table" and charData.name then
                    AddCandidate(charData.name)
                else
                    local extracted = string.match(fullKey, "%.([^%.]+)$")
                    if extracted then AddCandidate(extracted) end
                end
            end
        end
    end)

    -- 5. Match discovered account characters against our Guild Roster
    local newlyFound = 0
    local now = GetServerTime()
    for candName in pairs(candidateNames) do
        local rInfo = rosterMap[candName]
        if rInfo and rInfo.name then
            local canonicalName = rInfo.name
            if not acctChars[canonicalName] then
                newlyFound = newlyFound + 1
            end
            acctChars[canonicalName] = {
                name = canonicalName,
                class = rInfo.class or "WARRIOR",
                level = rInfo.level or 1,
                lastSeen = acctChars[canonicalName] and acctChars[canonicalName].lastSeen or now,
            }
        end
    end

    -- 6. If no Account Main is set yet and we found multiple characters on this account in the guild,
    -- automatically pick the highest-level character on this account as the default Main!
    GLF.db.accountMain = GLF.db.accountMain or {}
    local accountMain = GLF.db.accountMain[guildKey]
    if (not accountMain or accountMain == "") then
        local highestChar = nil
        local highestLevel = -1
        local count = 0
        for charName, info in pairs(acctChars) do
            count = count + 1
            local lvl = tonumber(info.level) or 1
            if lvl > highestLevel then
                highestLevel = lvl
                highestChar = charName
            end
        end
        if count >= 2 and highestChar then
            GLF.db.accountMain[guildKey] = highestChar
            accountMain = highestChar
        end
    end

    -- 7. Link all discovered account characters to accountMain in the Guild Alt Database
    if accountMain and accountMain ~= "" then
        local gdb = EnsureAltsDB()
        local changed = false
        for charName in pairs(acctChars) do
            if GLF:IsSamePlayer(charName, accountMain) then
                if gdb.alts.altToMain[charName] ~= nil then
                    gdb.alts.altToMain[charName] = nil
                    gdb.alts.updatedAt[charName] = now
                    changed = true
                end
            else
                if gdb.alts.altToMain[charName] ~= accountMain then
                    gdb.alts.altToMain[charName] = accountMain
                    gdb.alts.updatedAt[charName] = now
                    changed = true
                end
            end
        end
        if changed then
            GLF.Database:TouchSyncState("ALTS", GLF:GetPlayerShortName())
            self:BroadcastMyAccountMappings()
        end
    end

    return newlyFound
end

-- Automatically records the logged-in character on this account and links to Account Main if set
function AltManager:RegisterCurrentCharacterAndSync()
    local myName = GLF:GetPlayerShortName()
    local _, myClass = UnitClass("player")
    local myLevel = UnitLevel("player") or 1
    local _, myRace = UnitRace("player")
    local myFaction = UnitFactionGroup("player") or "Alliance"
    local gName = GetGuildInfo("player")

    GLF.db.accountCharacters = GLF.db.accountCharacters or {}
    GLF.db.accountCharacters[myName] = {
        name = myName,
        guildName = gName,
        class = myClass or "WARRIOR",
        level = myLevel,
        race = myRace,
        faction = myFaction,
        realm = GetRealmName(),
        lastSeen = GetServerTime(),
    }

    if not IsInGuild() then return end
    local guildKey = GLF:GetGuildKey()
    if guildKey == "Pending-LocalGuild" or guildKey == "Solo-LocalGuild" then return end

    GLF.db.accountCharacters[guildKey] = GLF.db.accountCharacters[guildKey] or {}
    GLF.db.accountMain = GLF.db.accountMain or {}

    GLF.db.accountCharacters[guildKey][myName] = {
        name = myName,
        class = myClass or "WARRIOR",
        level = myLevel,
        race = myRace,
        faction = myFaction,
        lastSeen = GetServerTime(),
    }

    -- Automatically import any other characters on this account from other installed addons
    self:DiscoverAccountCharactersFromGlobalAddons()

    -- Automatically promote any pending external alts that have joined the guild
    self:CheckAndPromotePendingExternalAlts()

    local accountMain = GLF.db.accountMain[guildKey]
    if accountMain and accountMain ~= "" then
        local gdb = EnsureAltsDB()
        local now = GetServerTime()
        local changed = false

        -- Ensure all account characters in this guild are linked to accountMain
        for charName in pairs(GLF.db.accountCharacters[guildKey]) do
            if GLF:IsSamePlayer(charName, accountMain) then
                if gdb.alts.altToMain[charName] ~= nil then
                    gdb.alts.altToMain[charName] = nil
                    gdb.alts.updatedAt[charName] = now
                    changed = true
                end
            else
                if gdb.alts.altToMain[charName] ~= accountMain then
                    gdb.alts.altToMain[charName] = accountMain
                    gdb.alts.updatedAt[charName] = now
                    changed = true
                end
            end
        end

        if changed then
            GLF.Database:TouchSyncState("ALTS", myName)
            GLF:Emit("GLF_ALTS_UPDATED")
            -- Broadcast our account's alt mappings only if a new link was actually established/changed
            self:BroadcastMyAccountMappings()
        end
    end
end

-- ============================================================================
-- Pending External Alts Queue (Max 10 per Account, 10-Day TTL, Auto-Promotion)
-- ============================================================================
function AltManager:GetPendingExternalAlts()
    GLF.db.pendingExternalAlts = GLF.db.pendingExternalAlts or {}
    local now = GetServerTime()
    local list = {}
    -- Prune expired entries (> 10 days = 864,000s)
    for altName, info in pairs(GLF.db.pendingExternalAlts) do
        if (now - (info.addedAt or 0)) > (10 * 86400) then
            GLF.db.pendingExternalAlts[altName] = nil
        else
            table.insert(list, {
                altName = altName,
                mainName = info.main,
                addedAt = info.addedAt,
                guildKey = info.guildKey,
            })
        end
    end
    table.sort(list, function(a, b) return (a.addedAt or 0) > (b.addedAt or 0) end)
    return list
end

function AltManager:AddPendingExternalAlt(altName, mainName)
    if not altName or altName == "" or not mainName or mainName == "" then
        return false, "Invalid character name."
    end
    altName = GLF:ShortName(strtrim(altName))
    mainName = GLF:ShortName(strtrim(mainName))

    GLF.db.pendingExternalAlts = GLF.db.pendingExternalAlts or {}
    local count = 0
    local now = GetServerTime()
    for k, info in pairs(GLF.db.pendingExternalAlts) do
        if (now - (info.addedAt or 0)) <= (10 * 86400) then
            count = count + 1
        else
            GLF.db.pendingExternalAlts[k] = nil
        end
    end

    if count >= 10 and not GLF.db.pendingExternalAlts[altName] then
        return false, "Account limit reached (Max 10 external alts)."
    end

    GLF.db.pendingExternalAlts[altName] = {
        main = mainName,
        guildKey = GLF:GetGuildKey(),
        addedAt = now,
    }
    return true
end

function AltManager:RemovePendingExternalAlt(altName)
    if not altName or not GLF.db.pendingExternalAlts then return end
    altName = GLF:ShortName(strtrim(altName))
    GLF.db.pendingExternalAlts[altName] = nil
end

function AltManager:CheckAndPromotePendingExternalAlts()
    if not IsInGuild() or not GLF.db.pendingExternalAlts then return end
    local rMap = GLF:GetAllGuildRosterMap()
    if not rMap then return end
    local myShort = GLF:GetPlayerShortName()
    local promoted = false

    for altName, info in pairs(GLF.db.pendingExternalAlts) do
        -- If altName is now online as the player OR found in the guild roster
        if GLF:IsSamePlayer(altName, myShort) or rMap[altName] or rMap[GLF:ShortName(altName)] then
            self:SetCharacterMain(altName, info.main)
            GLF.db.pendingExternalAlts[altName] = nil
            promoted = true
            GLF:Print(string.format("|cff38D975[Guild Ledger]|r External alt '|cff66CCFF%s|r' joined the guild and was automatically linked to Main '|cffFFD700%s|r'!", altName, info.main))
        end
    end
    if promoted then
        GLF:Emit("GLF_ALTS_UPDATED")
    end
end

-- Sets the Main character for this entire WoW account in the current guild and links all known account alts
function AltManager:SetMyMainCharacter(mainName)
    mainName = GLF:ShortName(strtrim(mainName or ""))
    if mainName == "" or mainName == "Unknown" then
        mainName = GLF:GetPlayerShortName()
    end

    local guildKey = GLF:GetGuildKey()
    GLF.db.accountMain = GLF.db.accountMain or {}
    GLF.db.accountMain[guildKey] = mainName

    local gName = GetGuildInfo("player")
    local realm = GetRealmName() or "Forever"
    if gName and gName ~= "" and realm and realm ~= "" and realm ~= "Unknown" then
        local altKey = gName .. "-" .. realm
        GLF.db.accountMain[altKey] = mainName
        GLF.db.accountGuilds = GLF.db.accountGuilds or {}
        if GLF.db.accountGuilds[altKey] then
            GLF.db.accountGuilds[altKey].mainName = mainName
        end
    end

    GLF.db.accountCharacters = GLF.db.accountCharacters or {}
    GLF.db.accountCharacters[guildKey] = GLF.db.accountCharacters[guildKey] or {}

    local myName = GLF:GetPlayerShortName()
    local _, myClass = UnitClass("player")
    GLF.db.accountCharacters[guildKey][myName] = {
        name = myName,
        class = myClass or "WARRIOR",
        level = UnitLevel("player") or 1,
        lastSeen = GetServerTime(),
    }

    local gdb = EnsureAltsDB()
    local now = GetServerTime()

    for charName in pairs(GLF.db.accountCharacters[guildKey]) do
        local existingKey = FindCanonicalKey(gdb.alts.altToMain, charName) or charName
        if GLF:IsSamePlayer(charName, mainName) then
            gdb.alts.altToMain[existingKey] = nil
            gdb.alts.updatedAt[existingKey] = now
            self:BroadcastSingleMapping(existingKey, "", now)
        else
            gdb.alts.altToMain[existingKey] = mainName
            gdb.alts.updatedAt[existingKey] = now
            self:BroadcastSingleMapping(existingKey, mainName, now)
        end
    end

    -- Also ensure that if mainName itself was previously marked as an alt of someone else, clear it
    local mainKey = FindCanonicalKey(gdb.alts.altToMain, mainName)
    if mainKey then
        gdb.alts.altToMain[mainKey] = nil
        gdb.alts.updatedAt[mainKey] = now
        self:BroadcastSingleMapping(mainKey, "", now)
    end

    -- Broadcast all alts mapped to this Main across the guild
    for altKey, mappedMain in pairs(gdb.alts.altToMain) do
        if GLF:IsSamePlayer(mappedMain, mainName) then
            local ts = gdb.alts.updatedAt[altKey] or now
            self:BroadcastSingleMapping(altKey, mainName, ts)
        end
    end

    GLF.Database:TouchSyncState("ALTS", myName)
    GLF:Emit("GLF_ALTS_UPDATED")

    local altCount = 0
    for charName in pairs(GLF.db.accountCharacters[guildKey]) do
        if not GLF:IsSamePlayer(charName, mainName) then
            altCount = altCount + 1
        end
    end
    GLF:Print(string.format("Account Main set to |cffE5B842%s|r (%d alt character(s) automatically linked).", mainName, altCount))
    return true
end

-- Returns true if the given character belongs to the local player's WoW account (current char or tracked account alt)
function AltManager:IsMyAccountCharacter(name)
    if not name or name == "" then return false end
    if GLF:IsSamePlayer(name, GLF:GetPlayerShortName()) then return true end
    local guildKey = GLF:GetGuildKey()
    local chars = GLF.db and GLF.db.accountCharacters and GLF.db.accountCharacters[guildKey]
    if chars then
        for charName in pairs(chars) do
            if GLF:IsSamePlayer(charName, name) then return true end
        end
    end
    local myMain = GLF.db and GLF.db.accountMain and GLF.db.accountMain[guildKey]
    if myMain and GLF:IsSamePlayer(myMain, name) then return true end
    return false
end

-- Permission check: Officers/GM may link/unlink anyone; regular members may link their own characters/alts
function AltManager:CanManageCharacter(altName, mainName)
    if GLF:IsPlayerOfficerOrGM() then return true end
    if self:IsMyAccountCharacter(altName) then return true end
    if mainName and mainName ~= "" and self:IsMyAccountCharacter(mainName) then return true end
    local myName = GLF:GetPlayerShortName()
    if GLF:IsSamePlayer(altName, myName) or (mainName and GLF:IsSamePlayer(mainName, myName)) then
        return true
    end
    return false
end

-- Manually links an Alt character to a Main character (usable for own characters or by Officers/GM for any guild member)
function AltManager:SetCharacterMain(altName, mainName)
    altName = strtrim(altName or "")
    mainName = strtrim(mainName or "")
    if altName == "" or mainName == "" then
        return false, "Please enter both an Alt character name and a Main character name."
    end
    altName = GLF:ShortName(altName)
    mainName = GLF:ShortName(mainName)
    if GLF:IsSamePlayer(altName, mainName) then
        return false, "An Alt character cannot be linked to itself as Main."
    end

    -- Regular members may link any character where they are the Main or Alt (or own account);
    -- Officers & the Guild Master can link any guild member's alts.
    if not self:CanManageCharacter(altName, mainName) then
        return false, "Only Officers and the Guild Master can link other players' characters.\nAs a guild member, you can link your own alts to your Main character."
    end

    -- Resolve canonical roster names if present in the guild roster
    local rosterMap = GLF:GetAllGuildRosterMap()
    for _, m in pairs(rosterMap) do
        if m.name and GLF:IsSamePlayer(m.name, altName) then altName = m.name end
        if m.name and GLF:IsSamePlayer(m.name, mainName) then mainName = m.name end
    end

    local gdb = EnsureAltsDB()
    local now = GetServerTime()

    -- Anti-Hijack Guard: If altName is already an established Main character with linked alts,
    -- only an Officer or the Guild Master can reassign them to become someone else's alt!
    if not GLF:IsPlayerOfficerOrGM() then
        local hasExistingAlts = false
        for a, m in pairs(gdb.alts.altToMain) do
            if GLF:IsSamePlayer(m, altName) and not GLF:IsSamePlayer(a, mainName) then
                hasExistingAlts = true
                break
            end
        end
        if hasExistingAlts then
            return false, string.format("'%s' is already registered as an active Main character with linked alts. Only Officers or the Guild Master can reassign an active Main character.", altName)
        end
    end

    -- Prevent circular chains: if mainName is currently registered as an alt of X, resolve to X
    local mainOfMain = GLF:GetMainForCharacter(mainName)
    if mainOfMain and not GLF:IsSamePlayer(mainOfMain, altName) then
        mainName = mainOfMain
    end

    -- Remove any old case-variant key
    local oldKey = FindCanonicalKey(gdb.alts.altToMain, altName)
    if oldKey and oldKey ~= altName then
        gdb.alts.altToMain[oldKey] = nil
    end

    -- Break reverse circular link if mainName was registered as alt of altName!
    local revKey = FindCanonicalKey(gdb.alts.altToMain, mainName)
    if revKey and GLF:IsSamePlayer(gdb.alts.altToMain[revKey], altName) then
        gdb.alts.altToMain[revKey] = nil
        if gdb.alts.updatedAt then gdb.alts.updatedAt[revKey] = nil end
    end

    gdb.alts.altToMain[altName] = mainName
    gdb.alts.updatedAt[altName] = now
    gdb.alts.manualLinks = gdb.alts.manualLinks or {}
    gdb.alts.manualLinks[altName] = true

    -- If the user linked their own character, also store accountMain & both characters in accountCharacters
    local myName = GLF:GetPlayerShortName()
    if GLF:IsSamePlayer(altName, myName) or GLF:IsSamePlayer(mainName, myName) then
        local guildKey = GLF:GetGuildKey()
        GLF.db.accountMain = GLF.db.accountMain or {}
        GLF.db.accountMain[guildKey] = mainName

        GLF.db.accountCharacters = GLF.db.accountCharacters or {}
        GLF.db.accountCharacters[guildKey] = GLF.db.accountCharacters[guildKey] or {}

        local rAlt = rosterMap[altName]
        local altAcct = GLF.db.accountCharacters[altName]
        GLF.db.accountCharacters[guildKey][altName] = GLF.db.accountCharacters[guildKey][altName] or {
            name = altName,
            class = (rAlt and rAlt.class) or (altAcct and altAcct.class) or "WARRIOR",
            level = (rAlt and rAlt.level) or (altAcct and altAcct.level) or 1,
            lastSeen = now,
        }
        if not GLF.db.accountCharacters[altName] then
            local activeG = GetGuildInfo("player") or (GLF.GetGuildName and GLF:GetGuildName())
            GLF.db.accountCharacters[altName] = {
                name = altName,
                guildName = (rAlt and activeG) or nil,
                class = (rAlt and rAlt.class) or "WARRIOR",
                level = (rAlt and rAlt.level) or 1,
                realm = GetRealmName(),
                lastSeen = now,
            }
        end
        local rMain = rosterMap[mainName]
        local mainAcct = GLF.db.accountCharacters[mainName]
        GLF.db.accountCharacters[guildKey][mainName] = GLF.db.accountCharacters[guildKey][mainName] or {
            name = mainName,
            class = (rMain and rMain.class) or (mainAcct and mainAcct.class) or "WARRIOR",
            level = (rMain and rMain.level) or (mainAcct and mainAcct.level) or 60,
            lastSeen = now,
        }
        if not GLF.db.accountCharacters[mainName] then
            local activeG = GetGuildInfo("player") or (GLF.GetGuildName and GLF:GetGuildName())
            GLF.db.accountCharacters[mainName] = {
                name = mainName,
                guildName = (rMain and activeG) or nil,
                class = (rMain and rMain.class) or "WARRIOR",
                level = (rMain and rMain.level) or 60,
                realm = GetRealmName(),
                lastSeen = now,
            }
        end
    end

    GLF.Database:TouchSyncState("ALTS", myName)
    self:BroadcastSingleMapping(altName, mainName, now)
    GLF:Emit("GLF_ALTS_UPDATED")
    GLF:Print(string.format("Linked alt |cff66CCFF%s|r -> Main |cffE5B842%s|r.", altName, mainName))
    return true
end

-- Unlinks an Alt character so it is treated as an independent Main character again
function AltManager:UnlinkCharacter(altName)
    altName = strtrim(altName or "")
    if altName == "" then return false end
    altName = GLF:ShortName(altName)

    local gdb = EnsureAltsDB()
    local key = FindCanonicalKey(gdb.alts.altToMain, altName) or altName

    local currentMain = gdb.alts.altToMain[key]
    if not GLF:IsPlayerOfficerOrGM()
        and not self:IsMyAccountCharacter(key)
        and not (currentMain and self:IsMyAccountCharacter(currentMain)) then
        GLF:Print("|cffF56565Only Officers and the Guild Master can unlink another player's characters.|r")
        return false
    end
    local now = GetServerTime()

    gdb.alts.altToMain[key] = nil
    gdb.alts.updatedAt[key] = now
    if gdb.alts.manualLinks then
        gdb.alts.manualLinks[key] = nil
    end

    GLF.Database:TouchSyncState("ALTS", GLF:GetPlayerShortName())
    self:BroadcastSingleMapping(key, "", now)
    GLF:Emit("GLF_ALTS_UPDATED")
    GLF:Print(string.format("Unlinked character |cff66CCFF%s|r.", key))
    return true
end

-- Broadcasts a single alt -> main mapping (or "" to unlink) over GUILD addon channel
function AltManager:BroadcastSingleMapping(altName, mainName, updatedAt)
    if not IsInGuild() or not GLF.SyncEngine then return end
    local map = {
        a = altName,
        m = mainName or "",
        u = updatedAt or GetServerTime(),
    }
    -- Attach optional cross-faction / external alt metadata (faction, class, level) if known locally
    local guildKey = GLF.GetGuildKey and GLF:GetGuildKey()
    local acctInfo = FindAccountCharInfo(altName, guildKey)
    local gdb = EnsureAltsDB()
    local metaKey = FindCanonicalKey(gdb.alts.meta, altName)
    local meta = (metaKey and gdb.alts.meta[metaKey]) or nil
    local fac = (acctInfo and acctInfo.faction) or (meta and meta.f)
    if not fac and acctInfo and acctInfo.race then
        if HORDE_RACES[acctInfo.race] then fac = "Horde"
        elseif ALLIANCE_RACES[acctInfo.race] then fac = "Alliance" end
    end
    if fac == "Horde" or fac == "H" then map.f = "H"
    elseif fac == "Alliance" or fac == "A" then map.f = "A" end
    local cls = (acctInfo and acctInfo.class) or (meta and meta.c)
    local lvl = (acctInfo and acctInfo.level) or (meta and meta.l)
    if cls and cls ~= "" then map.c = cls end
    if lvl and tonumber(lvl) and tonumber(lvl) > 0 then map.l = tonumber(lvl) end
    if map.f or map.c or map.l then
        gdb.alts.meta[altName] = { f = map.f, c = map.c, l = map.l }
    end

    local payload = GLF.SyncEngine:EncodeMap(map)
    GLF.SyncEngine:QueueMessage("ALT_MAP", payload, "GUILD")
end

-- Broadcasts all mappings for this account's characters
function AltManager:BroadcastMyAccountMappings()
    if not IsInGuild() or not GLF.SyncEngine then return end
    local guildKey = GLF:GetGuildKey()
    local accountMain = GLF.db.accountMain and GLF.db.accountMain[guildKey]
    if not accountMain or accountMain == "" then return end

    local gdb = EnsureAltsDB()
    local chars = (GLF.db.accountCharacters and GLF.db.accountCharacters[guildKey]) or {}
    local batch = {}
    for charName in pairs(chars) do
        if not GLF:IsSamePlayer(charName, accountMain) then
            local ts = gdb.alts.updatedAt[charName] or GetServerTime()
            table.insert(batch, charName .. ":" .. accountMain .. ":" .. tostring(ts))
        end
    end
    if #batch > 0 then
        local payload = GLF.SyncEngine:EncodeMap({
            b = table.concat(batch, "|"),
        })
        GLF.SyncEngine:QueueMessage("ALT_MAP", payload, "GUILD", nil, "ALT_MAP:MY_ACCT")
    end
end

-- Broadcasts all known guild alt mappings to a peer or channel during state sync
function AltManager:BroadcastAllAltMappings(channel, target)
    if not GLF.SyncEngine then return end
    local gdb = EnsureAltsDB()
    local entries = {}
    for altName, mainName in pairs(gdb.alts.altToMain) do
        if mainName and mainName ~= "" then
            local ts = gdb.alts.updatedAt[altName] or 0
            table.insert(entries, altName .. ":" .. mainName .. ":" .. tostring(ts))
        end
    end
    if #entries == 0 then
        -- Send empty batch with current revision so peer updates its altsRev and stops querying ALT_REQ!
        local payload = GLF.SyncEngine:EncodeMap({
            b = "",
            r = gdb.syncState.altsRev or 0,
        })
        GLF.SyncEngine:QueueMessage("ALT_MAP", payload, channel or "GUILD", target)
        return
    end

    -- Pack up to 5 mappings per packet (safely below 210-byte boundary to avoid packet fragmentation drops)
    local batch = {}
    for i, item in ipairs(entries) do
        table.insert(batch, item)
        if #batch >= 5 or i == #entries then
            local payload = GLF.SyncEngine:EncodeMap({
                b = table.concat(batch, "|"),
                r = gdb.syncState.altsRev or 0,
            })
            GLF.SyncEngine:QueueMessage("ALT_MAP", payload, channel or "GUILD", target)
            batch = {}
        end
    end
end

-- Requests a full alt mapping broadcast from an online peer or the entire guild
function AltManager:RequestAltMappings(targetPlayer)
    if not IsInGuild() or not GLF.SyncEngine then return end
    local now = GetTime()
    self.lastAltReqTime = self.lastAltReqTime or 0
    if (now - self.lastAltReqTime) < 300 then
        return -- Rate limit to once every 5 minutes to prevent network spam
    end
    self.lastAltReqTime = now

    if targetPlayer and targetPlayer ~= "" and not GLF:IsSamePlayer(targetPlayer, GLF:GetPlayerShortName()) then
        GLF.SyncEngine:QueueMessage("ALT_REQ", "", "WHISPER", targetPlayer)
    else
        -- Prefer querying an online officer or peer via WHISPER to avoid guild-wide broadcast storms
        local peers = (GLF.GetOnlineGuildMembers and GLF:GetOnlineGuildMembers()) or {}
        local chosen = nil
        local myName = GLF:GetPlayerShortName()
        for _, p in ipairs(peers) do
            local pName = type(p) == "table" and (p.name or p.fullName) or p
            if pName and not GLF:IsSamePlayer(pName, myName) then
                if GLF.IsNameOfficerOrGM and GLF:IsNameOfficerOrGM(pName) then
                    chosen = pName
                    break
                elseif not chosen then
                    chosen = pName
                end
            end
        end

        if chosen then
            GLF.SyncEngine:QueueMessage("ALT_REQ", "", "WHISPER", chosen)
        else
            GLF.SyncEngine:QueueMessage("ALT_REQ", "", "GUILD")
        end
    end
end

-- Handles incoming ALT_MAP packets (both single updates and bulk state sync batches)
function AltManager:OnSyncAltMap(kv, sender)
    if not kv then return end
    local gdb = EnsureAltsDB()
    local changed = false
    local maxTs = gdb.syncState.altsRev or 0

    local myName = GLF:GetPlayerShortName()
    local isSenderOfficer = sender and (sender == myName or GLF:IsNameOfficerOrGM(sender))

    -- Fast lookup for Rule 2: pre-aggregate mains who already have alts
    local mainsWithAlts = nil
    if not isSenderOfficer then
        mainsWithAlts = {}
        for a, m in pairs(gdb.alts.altToMain) do
            if m and m ~= "" then
                local lowerM = string.lower(m)
                mainsWithAlts[lowerM] = mainsWithAlts[lowerM] or {}
                mainsWithAlts[lowerM][string.lower(a)] = true
            end
        end
    end

    local function CanAcceptRemoteMapping(altKey, targetMain)
        -- Rule 1: Never allow non-officers to hijack or re-map the local player's own characters
        local isMyChar = self:IsMyAccountCharacter(altKey) or GLF:IsSamePlayer(altKey, myName)
        if isMyChar and not isSenderOfficer then
            return false
        end

        -- Rule 2: Never allow non-officers to demote an active Main character who already has existing alts
        if targetMain and targetMain ~= "" and not isSenderOfficer and mainsWithAlts then
            local existingAlts = mainsWithAlts[string.lower(altKey)]
            if existingAlts then
                local lowerTarget = string.lower(targetMain)
                for existingAlt, _ in pairs(existingAlts) do
                    if existingAlt ~= lowerTarget then
                        return false
                    end
                end
            end
        end

        return true
    end

    -- Batch format: b = "Alt1:Main1:ts1|Alt2:Main2:ts2"
    if kv.b and kv.b ~= "" then
        for entry in string.gmatch(kv.b, "([^|;]+)") do
            local altName, mainName, tsStr = string.match(entry, "^([^:]+):([^:]*):?(%d*)$")
            if altName and altName ~= "" then
                local ts = tonumber(tsStr) or GetServerTime()
                if ts > maxTs then maxTs = ts end
                local key = FindCanonicalKey(gdb.alts.altToMain, altName) or altName
                local localTs = gdb.alts.updatedAt[key] or 0
                if ts >= localTs then
                    local desiredMain = (mainName and mainName ~= "" and not GLF:IsSamePlayer(key, mainName)) and mainName or nil
                    local currentMain = gdb.alts.altToMain[key]
                    if currentMain == desiredMain then
                        if ts > localTs then
                            gdb.alts.updatedAt[key] = ts
                        end
                    elseif CanAcceptRemoteMapping(key, desiredMain) then
                        gdb.alts.altToMain[key] = desiredMain
                        gdb.alts.updatedAt[key] = ts
                        changed = true
                        if mainsWithAlts and desiredMain then
                            local lm = string.lower(desiredMain)
                            mainsWithAlts[lm] = mainsWithAlts[lm] or {}
                            mainsWithAlts[lm][string.lower(key)] = true
                        end
                    end
                end
            end
        end
    elseif kv.a and kv.a ~= "" then
        -- Single mapping format: a = altName, m = mainName (or "" to unlink), u = updatedAt
        local altName = GLF:ShortName(kv.a)
        local mainName = (kv.m and kv.m ~= "") and GLF:ShortName(kv.m) or ""
        local ts = tonumber(kv.u) or GetServerTime()
        if ts > maxTs then maxTs = ts end
        local key = FindCanonicalKey(gdb.alts.altToMain, altName) or altName
        local localTs = gdb.alts.updatedAt[key] or 0

        if kv.f or kv.c or kv.l then
            gdb.alts.meta[key] = gdb.alts.meta[key] or {}
            if kv.f == "H" or kv.f == "A" then gdb.alts.meta[key].f = kv.f end
            if kv.c and kv.c ~= "" then gdb.alts.meta[key].c = kv.c end
            if kv.l and tonumber(kv.l) and tonumber(kv.l) > 0 then gdb.alts.meta[key].l = tonumber(kv.l) end
        end

        if ts >= localTs then
            local desiredMain = (mainName and mainName ~= "" and not GLF:IsSamePlayer(key, mainName)) and mainName or nil
            local currentMain = gdb.alts.altToMain[key]
            if currentMain == desiredMain then
                if ts > localTs then
                    gdb.alts.updatedAt[key] = ts
                end
            elseif CanAcceptRemoteMapping(key, desiredMain) then
                gdb.alts.altToMain[key] = desiredMain
                gdb.alts.updatedAt[key] = ts
                changed = true
            end
        end
    end

    -- Passive CRDT timestamp update: advance altsRev strictly up to max received timestamp or peer revision.
    if kv.r then
        local peerRev = tonumber(kv.r) or 0
        if peerRev > maxTs then maxTs = peerRev end
    end

    -- Crucial: NEVER call TouchSyncState("ALTS") on incoming packets! TouchSyncState sets
    -- altsRev = GetServerTime() which triggers an infinite ping-pong broadcast avalanche!
    if maxTs > (gdb.syncState.altsRev or 0) then
        gdb.syncState.altsRev = maxTs
    end

    if changed then
        GLF:Emit("GLF_ALTS_UPDATED")
    end
end

-- Checks whether a character is currently active on Battle.net (friend list)
function AltManager:CheckBNetForCharacter(charName)
    if not charName or charName == "" or not BNGetNumFriends then
        return false, nil, nil
    end

    local cleanTarget = GLF:ShortName(charName)
    local numFriends = BNGetNumFriends() or 0
    for i = 1, numFriends do
        if C_BattleNet and C_BattleNet.GetFriendAccountInfo then
            local acc = C_BattleNet.GetFriendAccountInfo(i)
            if acc and acc.gameAccountInfo and acc.gameAccountInfo.isOnline then
                local game = acc.gameAccountInfo
                local prog = tostring(game.clientProgram or "")
                if prog == "WoW" or prog == "BSAp" or (BNET_CLIENT_WOW and prog == BNET_CLIENT_WOW) then
                    local cName = game.characterName
                    if cName and GLF:IsSamePlayer(cName, cleanTarget) then
                        return true, game.areaName, game.characterLevel, game.factionName
                    end
                end
            end
            local numGames = (C_BattleNet.GetFriendNumGameAccounts and C_BattleNet.GetFriendNumGameAccounts(i)) or 0
            for gIdx = 1, numGames do
                local game = C_BattleNet.GetFriendGameAccountInfo(i, gIdx)
                if game and game.isOnline then
                    local prog = tostring(game.clientProgram or "")
                    if prog == "WoW" or (BNET_CLIENT_WOW and prog == BNET_CLIENT_WOW) then
                        local cName = game.characterName
                        if cName and GLF:IsSamePlayer(cName, cleanTarget) then
                            return true, game.areaName, game.characterLevel, game.factionName
                        end
                    end
                end
            end
        else
            local numToon = (BNGetNumFriendGameAccounts and BNGetNumFriendGameAccounts(i)) or 1
            for t = 1, numToon do
                if BNGetFriendGameAccountInfo then
                    local _, toonName, client, _, _, _, factionName, _, _, zoneName, level = BNGetFriendGameAccountInfo(i, t)
                    if (client == "WoW" or client == BNET_CLIENT_WOW) and toonName and GLF:IsSamePlayer(toonName, cleanTarget) then
                        return true, zoneName, level, factionName
                    end
                elseif BNGetFriendInfo then
                    local _, _, _, toonName, _, isOnline, client, _, _, _, _, _, _, _, _, _, _, _, _, _, _, zoneName, level = BNGetFriendInfo(i)
                    if isOnline and (client == "WoW" or client == BNET_CLIENT_WOW) and toonName and GLF:IsSamePlayer(toonName, cleanTarget) then
                        return true, zoneName, level
                    end
                end
            end
        end
    end
    return false, nil, nil
end

-- Invalidates the base groups cache whenever alt mappings or guild roster change
function AltManager:InvalidateGroupsCache()
    self._cachedBaseGroups = nil
    self._cachedTotals = nil
end

-- Builds a structured, sorted directory of Main characters and their linked Alts for UI display
function AltManager:GetGroupedMainsAndAlts(searchQuery, onlineOnly, onlyWithAlts, unlinkedOnly)
    local query = string.lower(strtrim(searchQuery or ""))

    if not self._cachedBaseGroups then
        self:DiscoverAccountCharactersFromGlobalAddons()
        self:SanitizeAltsDatabase()
        local gdb = EnsureAltsDB()
        local rosterMap = GLF:GetAllGuildRosterMap()

        -- Index guild roster in O(n) by canonical full name
        local memberInfoByName = {}
        for _, m in pairs(rosterMap) do
            local fullName = m.name
            if fullName and not memberInfoByName[fullName] then
                memberInfoByName[fullName] = {
                    name = fullName,
                    class = m.class or "WARRIOR",
                    level = m.level or 1,
                    rankName = m.rankName or "Member",
                    rankIndex = m.rankIndex or 99,
                    online = m.online and true or false,
                    zone = m.zone or "",
                    note = m.note or "",
                    officerNote = m.officerNote or "",
                }
            end
        end

    local function FindRosterInfo(name)
        if not name then return nil end
        if memberInfoByName[name] then return memberInfoByName[name] end
        local found = GLF:FindGuildMemberInfo(name)
        if found and found.name and memberInfoByName[found.name] then
            return memberInfoByName[found.name]
        end
        return nil
    end

    local guildKey = GLF:GetGuildKey()
    local myCurrentName = GLF:GetPlayerShortName()

    local function ResolveAltInfo(altName)
        local rInfo = FindRosterInfo(altName)
        if rInfo then
            return {
                name = rInfo.name,
                class = rInfo.class,
                level = rInfo.level,
                rankName = rInfo.rankName,
                rankIndex = rInfo.rankIndex,
                online = rInfo.online,
                zone = rInfo.zone,
                note = rInfo.note or "",
                inGuild = true,
                guildStatus = "GUILD_MEMBER",
                badgeText = nil,
            }
        end

        -- Character is not in the guild roster! (Case-insensitive accountCharacters + synced meta lookup)
        local acctInfo = FindAccountCharInfo(altName, guildKey)
        local metaKey = gdb.alts and gdb.alts.meta and FindCanonicalKey(gdb.alts.meta, altName)
        local syncedMeta = (metaKey and gdb.alts.meta[metaKey]) or nil

        -- Filter guild-affiliation display if character is on a different ruleset, but preserve faction/class/level!
        local sameRuleset = true
        if acctInfo and acctInfo.realm and not GLF:IsSameRuleset(acctInfo.realm, GetRealmName()) then
            sameRuleset = false
        end

        local myCurrentGuild = GetGuildInfo("player") or (GLF.GetGuildName and GLF:GetGuildName()) or ""
        local otherGuild = sameRuleset and acctInfo and acctInfo.guildName or nil
        local isPending = GLF.db and GLF.db.pendingExternalAlts and (GLF.db.pendingExternalAlts[altName] or GLF.db.pendingExternalAlts[GLF:ShortName(altName)])

        local isOnline = GLF:IsSamePlayer(altName, myCurrentName)
        local isBNetOnline = false
        local bnetZone = nil
        local bnetLevel = nil
        local bnetFaction = nil

        -- If not locally logged in as this character, check if active on Battle.net
        if not isOnline then
            isBNetOnline, bnetZone, bnetLevel, bnetFaction = self:CheckBNetForCharacter(altName)
            if isBNetOnline then
                isOnline = true
            end
        end

        local myFaction = (UnitFactionGroup and UnitFactionGroup("player")) or "Alliance"
        local altFaction = (acctInfo and acctInfo.faction)
            or (bnetFaction and (bnetFaction == "Horde" or bnetFaction == "Alliance") and bnetFaction)
            or nil
        if not altFaction and acctInfo and acctInfo.race then
            if HORDE_RACES[acctInfo.race] then
                altFaction = "Horde"
            elseif ALLIANCE_RACES[acctInfo.race] then
                altFaction = "Alliance"
            end
        end
        if not altFaction and syncedMeta and syncedMeta.f then
            if syncedMeta.f == "H" or syncedMeta.f == "Horde" then
                altFaction = "Horde"
            elseif syncedMeta.f == "A" or syncedMeta.f == "Alliance" then
                altFaction = "Alliance"
            end
        end

        local isCrossFaction = false
        local crossFactionName = nil
        local crossFactionIcon = nil

        if altFaction and altFaction ~= myFaction then
            isCrossFaction = true
            crossFactionName = altFaction
            if altFaction == "Horde" then
                crossFactionIcon = "|TInterface\\TargetingFrame\\UI-PVP-Horde:14:14:0:0:64:64:0:38:0:38|t"
            else
                crossFactionIcon = "|TInterface\\TargetingFrame\\UI-PVP-Alliance:14:14:0:0:64:64:0:38:0:38|t"
            end
        end

        local guildStatus = "UNGUILDED"
        local badgeText = "|cffE5B842[Unguilded Alt]|r"
        local rankDesc = "Unguilded"

        if isCrossFaction then
            guildStatus = "CROSS_FACTION_ALT"
            local colorCode = (crossFactionName == "Horde") and "cffE53E3E" or "cff3182CE"
            badgeText = string.format("%s |%s[%s Alt]|r", crossFactionIcon, colorCode, crossFactionName)
            rankDesc = crossFactionName .. " Alt"
        elseif isPending then
            guildStatus = "PENDING"
            badgeText = "|cff38D975[Pending Invite]|r"
            rankDesc = "Pending Invite"
        elseif otherGuild and otherGuild ~= "" and otherGuild ~= myCurrentGuild and otherGuild ~= "LocalGuild" and otherGuild ~= "Pending-LocalGuild" and otherGuild ~= "Solo-LocalGuild" then
            guildStatus = "OTHER_GUILD"
            badgeText = string.format("|cff9F7AEA[In <%s>]|r", otherGuild)
            rankDesc = "In <" .. otherGuild .. ">"
        else
            guildStatus = "UNGUILDED"
            badgeText = "|cffE5B842[Unguilded Alt]|r"
            rankDesc = "Unguilded"
        end

        return {
            name = altName,
            class = (acctInfo and acctInfo.class) or (syncedMeta and syncedMeta.c) or "WARRIOR",
            level = bnetLevel or (acctInfo and acctInfo.level) or (syncedMeta and syncedMeta.l) or 1,
            race = (acctInfo and acctInfo.race) or nil,
            faction = altFaction,
            isCrossFaction = isCrossFaction,
            crossFactionName = crossFactionName,
            crossFactionIcon = crossFactionIcon,
            isHorde = (altFaction == "Horde"),
            rankName = rankDesc,
            rankIndex = 99,
            online = isOnline,
            isBNetOnline = isBNetOnline,
            zone = isBNetOnline and (bnetZone or "") or (isOnline and GetRealZoneText() or ""),
            inGuild = false,
            guildStatus = guildStatus,
            badgeText = badgeText,
            otherGuild = otherGuild,
        }
    end

    -- Group by Main character
    local groupsByMain = {}
    local groupsByMainLower = {}
    local function GetOrCreateMainGroup(mainName)
        local low = string.lower(mainName)
        if groupsByMainLower[low] then
            return groupsByMainLower[low]
        end
        local info = FindRosterInfo(mainName)
        local inGuild = (info ~= nil)
        if not info then
            local acctInfo = (GLF.db and GLF.db.accountCharacters and GLF.db.accountCharacters[mainName])
                or (GLF.db and GLF.db.accountCharacters and GLF.db.accountCharacters[guildKey] and GLF.db.accountCharacters[guildKey][mainName])
            info = {
                name = mainName,
                class = (acctInfo and acctInfo.class) or "WARRIOR",
                level = (acctInfo and acctInfo.level) or 60,
                rankName = "External Main",
                rankIndex = 99,
                online = GLF:IsSamePlayer(mainName, myCurrentName),
                zone = "",
                note = "",
            }
        end
        local grp = {
            mainName = info.name,
            mainClass = info.class,
            mainLevel = info.level,
            mainRank = info.rankName,
            mainRankIndex = info.rankIndex,
            mainOnline = info.online,
            mainZone = info.zone,
            mainNote = info.note or "",
            inGuild = inGuild,
            alts = {},
            anyOnline = info.online,
            activeOnlineChar = info.online and info.name or nil,
        }
        groupsByMain[info.name] = grp
        groupsByMainLower[string.lower(info.name)] = grp
        groupsByMainLower[low] = grp
        return grp
    end

    -- 1. First pass: break circular loops in gdb.alts.altToMain and process explicit alt -> main mappings
    for altName, mainName in pairs(gdb.alts.altToMain) do
        local rev = gdb.alts.altToMain[mainName]
        if rev and GLF:IsSamePlayer(rev, altName) then
            local altInfo = FindRosterInfo(altName)
            local mainInfo = FindRosterInfo(mainName)
            local aRank = (altInfo and altInfo.rankIndex) or 99
            local mRank = (mainInfo and mainInfo.rankIndex) or 99
            local aLvl = (altInfo and altInfo.level) or 1
            local mLvl = (mainInfo and mainInfo.level) or 1

            if aRank < mRank or (aRank == mRank and aLvl > mLvl) then
                gdb.alts.altToMain[altName] = nil
            else
                gdb.alts.altToMain[mainName] = nil
            end
        end
    end

    for altName, mainName in pairs(gdb.alts.altToMain) do
        if mainName and mainName ~= "" and not GLF:IsSamePlayer(altName, mainName) then
            local grp = GetOrCreateMainGroup(mainName)
            local altInfo = ResolveAltInfo(altName)
            local alreadyAdded = false
            for _, existingAlt in ipairs(grp.alts) do
                if GLF:IsSamePlayer(existingAlt.name, altInfo.name) then
                    alreadyAdded = true
                    break
                end
            end
            if not alreadyAdded then
                table.insert(grp.alts, altInfo)
                if altInfo.online then
                    grp.anyOnline = true
                    if not grp.activeOnlineChar then
                        grp.activeOnlineChar = altInfo.name
                    end
                end
            end
        end
    end

    -- 1.5. Intelligent Auto-Discovery from Guild Note and Rank via Unified Entity Resolver
    -- Discovers alts and links them under their 100% full canonical Main character!
    local unlinkedAlts = {}
    local resolvedAltMap = {}

    for memberName, mInfo in pairs(memberInfoByName) do
        local dbMain = GLF:GetMainForCharacter(memberName, false)
        if not dbMain then
            local identity = GLF:ResolveGuildCharacterIdentity(memberName, mInfo.rankName, mInfo.rankIndex, mInfo.note, mInfo.officerNote)
            if identity and identity.isAlt then
                resolvedAltMap[memberName] = true
                if identity.mainName and not GLF:IsSamePlayer(identity.mainName, memberName) then
                    local grp = GetOrCreateMainGroup(identity.mainName)
                    local altInfo = ResolveAltInfo(memberName)
                    local alreadyAdded = false
                    for _, existingAlt in ipairs(grp.alts) do
                        if GLF:IsSamePlayer(existingAlt.name, altInfo.name) then
                            alreadyAdded = true
                            break
                        end
                    end
                    if not alreadyAdded then
                        altInfo.discoveredFromNote = true
                        table.insert(grp.alts, altInfo)
                        if altInfo.online then
                            grp.anyOnline = true
                            if not grp.activeOnlineChar then
                                grp.activeOnlineChar = altInfo.name
                            end
                        end
                    end
                else
                    table.insert(unlinkedAlts, memberName)
                end
            end
        else
            resolvedAltMap[memberName] = true
        end
    end

    -- 2. Second pass: add remaining guild roster members who are TRUE Mains
    for memberName in pairs(memberInfoByName) do
        if not resolvedAltMap[memberName] then
            GetOrCreateMainGroup(memberName)
        end
    end

    -- 2.5 Pass: Add Unlinked Alts as [ALT] cards so they are visible to Officers
    -- but NEVER marked as [MAIN]!
    for _, altMemberName in ipairs(unlinkedAlts) do
        local rInfo = FindRosterInfo(altMemberName)
        if rInfo then
            local grp = {
                mainName = rInfo.name,
                mainClass = rInfo.class,
                mainLevel = rInfo.level,
                mainRank = rInfo.rankName,
                mainRankIndex = rInfo.rankIndex,
                mainOnline = rInfo.online,
                mainZone = rInfo.zone,
                mainNote = rInfo.note or "",
                inGuild = true,
                alts = {},
                anyOnline = rInfo.online,
                activeOnlineChar = rInfo.online and rInfo.name or nil,
                isUnlinkedAlt = true,
            }
            groupsByMain[rInfo.name] = grp
        end
    end

    -- Anti-Loop Guard: A character cannot be a Main Group if they are already an alt in another Main Group!
    local allAltsSet = {}
    for _, grp in pairs(groupsByMain) do
        for _, alt in ipairs(grp.alts) do
            allAltsSet[string.lower(alt.name)] = true
        end
    end

    for mainKey, grp in pairs(groupsByMain) do
        if allAltsSet[string.lower(grp.mainName)] then
            groupsByMain[mainKey] = nil
        end
    end

        -- Count true mains and alts
        local totalTrueMains = 0
        local totalLinkedAlts = 0
        local totalUnlinkedAlts = 0
        local baseList = {}

        for _, grp in pairs(groupsByMain) do
            table.sort(grp.alts, function(a, b)
                -- Category ordering:
                -- 1: In-guild alts (top of list)
                -- 2: Unguilded / other-guild same-faction alts (penultimate positions)
                -- 3: Cross-faction alts (last positions at the very bottom)
                local catA = a.isCrossFaction and 3 or (a.inGuild and 1 or 2)
                local catB = b.isCrossFaction and 3 or (b.inGuild and 1 or 2)
                if catA ~= catB then
                    return catA < catB
                end

                if a.online ~= b.online then return a.online end
                if a.level ~= b.level then return a.level > b.level end
                return a.name < b.name
            end)

            local guildAltCount = 0
            for _, alt in ipairs(grp.alts) do
                if alt.inGuild then
                    guildAltCount = guildAltCount + 1
                end
            end
            grp.guildAltCount = guildAltCount

            if grp.isUnlinkedAlt then
                if grp.inGuild then
                    totalUnlinkedAlts = totalUnlinkedAlts + 1
                end
            else
                if grp.inGuild then
                    totalTrueMains = totalTrueMains + 1
                end
                for _, alt in ipairs(grp.alts) do
                    -- Strictly count ONLY in-guild alts into guild statistics (never unguilded account alts)
                    if alt.inGuild then
                        totalLinkedAlts = totalLinkedAlts + 1
                    end
                end
            end

            table.insert(baseList, grp)
        end

        self._cachedBaseGroups = baseList
        self._cachedTotals = {
            totalTrueMains = totalTrueMains,
            totalLinkedAlts = totalLinkedAlts,
            totalUnlinkedAlts = totalUnlinkedAlts,
            totalMembers = totalTrueMains + totalLinkedAlts + totalUnlinkedAlts,
        }
    end

    local totals = self._cachedTotals or { totalTrueMains = 0, totalLinkedAlts = 0, totalUnlinkedAlts = 0, totalMembers = 0 }
    local totalTrueMains = totals.totalTrueMains
    local totalLinkedAlts = totals.totalLinkedAlts
    local totalUnlinkedAlts = totals.totalUnlinkedAlts
    local totalMembers = totals.totalMembers

    -- 3. Filter the cached base groups in memory (O(n) fast, < 0.1ms without rescanning roster/notes)
    local results = {}

    for _, grp in ipairs(self._cachedBaseGroups) do
        local passOnline = (not onlineOnly) or grp.anyOnline
        local passAltFilter = (not onlyWithAlts) or (grp.guildAltCount > 0)
        local passUnlinkedFilter = (not unlinkedOnly) or grp.isUnlinkedAlt
        if unlinkedOnly then
            passAltFilter = true
        end

        local passSearch = true

        if query ~= "" then
            passSearch = false
            local mainMatch = string.find(string.lower(grp.mainName), query, 1, true)
                or string.find(string.lower(grp.mainRank or ""), query, 1, true)
                or string.find(string.lower(grp.mainClass or ""), query, 1, true)
                or string.find(string.lower(grp.mainZone or ""), query, 1, true)
                or string.find(string.lower(grp.mainNote or ""), query, 1, true)

            local anyAltMatch = false
            for _, alt in ipairs(grp.alts) do
                local altMatch = string.find(string.lower(alt.name), query, 1, true)
                    or string.find(string.lower(alt.class or ""), query, 1, true)
                    or string.find(string.lower(alt.rankName or ""), query, 1, true)
                    or string.find(string.lower(alt.zone or ""), query, 1, true)
                    or string.find(string.lower(alt.note or ""), query, 1, true)
                if altMatch then
                    anyAltMatch = true
                    alt._searchMatch = true
                else
                    alt._searchMatch = false
                end
            end

            if mainMatch or anyAltMatch then
                passSearch = true
            end
        end

        if passOnline and passAltFilter and passUnlinkedFilter and passSearch then
            table.insert(results, grp)
        end
    end

    local myAccountMain = self:GetMyAccountMain()
    table.sort(results, function(a, b)
        -- 1. Always pin the player's own Main group at the very top of the directory
        if myAccountMain then
            local aIsMine = GLF:IsSamePlayer(a.mainName, myAccountMain)
            local bIsMine = GLF:IsSamePlayer(b.mainName, myAccountMain)
            if aIsMine ~= bIsMine then return aIsMine end
        end

        -- 2. Sort strictly by Guild Rank from highest to lowest (Rank 0 = Guild Master, Rank 1 = Officer, etc.)
        local aRank = tonumber(a.mainRankIndex) or 99
        local bRank = tonumber(b.mainRankIndex) or 99
        if aRank ~= bRank then
            return aRank < bRank
        end

        -- 3. Within the same guild rank, show online members first
        if a.anyOnline ~= b.anyOnline then
            return a.anyOnline
        end

        -- 4. Members with linked alts first
        local aHasAlts = (#a.alts > 0)
        local bHasAlts = (#b.alts > 0)
        if aHasAlts ~= bHasAlts then
            return aHasAlts
        end

        -- 5. Level (highest level first)
        local aLvl = tonumber(a.mainLevel) or 0
        local bLvl = tonumber(b.mainLevel) or 0
        if aLvl ~= bLvl then
            return aLvl > bLvl
        end

        -- 6. Alphabetical by character name
        return a.mainName < b.mainName
    end)

    return results, totalTrueMains, totalLinkedAlts, totalUnlinkedAlts, totalMembers
end

-- ============================================================================
-- Database Sanitizer: Purges self-links, corrupted entries & truncated name duplicates
-- ============================================================================
function AltManager:SanitizeAltsDatabase()
    local gdb = EnsureAltsDB()
    if not gdb or not gdb.alts or not gdb.alts.altToMain then return end

    local cleanedAny = false
    local toDelete = {}

    for altName, mainName in pairs(gdb.alts.altToMain) do
        -- 1. Self-link: A character cannot be an alt of itself!
        if GLF:IsSamePlayer(altName, mainName) then
            table.insert(toDelete, altName)
        else
            -- 2. Truncated first name: e.g. "Cube" when main is "Cube Ix"
            local firstMain = string.match(string.lower(mainName), "^([^%s%-]+)")
            local lowAlt = string.lower(altName)
            if firstMain and lowAlt == firstMain and string.len(mainName) > string.len(altName) then
                table.insert(toDelete, altName)
            end

            -- 3. Circular Loop Detection: A -> B and B -> A
            local rev = gdb.alts.altToMain[mainName]
            if rev and GLF:IsSamePlayer(rev, altName) then
                local altInfo = GLF:FindGuildMemberInfo(altName)
                local mainInfo = GLF:FindGuildMemberInfo(mainName)
                local aRank = (altInfo and altInfo.rankIndex) or 99
                local mRank = (mainInfo and mainInfo.rankIndex) or 99
                local aLvl = (altInfo and altInfo.level) or 1
                local mLvl = (mainInfo and mainInfo.level) or 1

                if aRank < mRank or (aRank == mRank and aLvl > mLvl) then
                    table.insert(toDelete, altName)
                else
                    table.insert(toDelete, mainName)
                end
            else
                -- 4. Inverted/Invalid Link Detection:
                -- E.g. A character who is Member/Officer, Lv.60, or note says "MAIN" linked as alt to a Lv.3 Alt
                local altInfo = GLF:FindGuildMemberInfo(altName)
                local mainInfo = GLF:FindGuildMemberInfo(mainName)
                if altInfo and mainInfo then
                    local aRank = (altInfo and altInfo.rankIndex) or 99
                    local mRank = (mainInfo and mainInfo.rankIndex) or 99
                    local aLvl = (altInfo and altInfo.level) or 1
                    local mLvl = (mainInfo and mainInfo.level) or 1
                    local aNote = string.lower(altInfo.note or "")
                    local mNote = string.lower(mainInfo.note or "")
                    local mRankName = string.lower(mainInfo.rankName or "")
                    local aRankName = string.lower(altInfo.rankName or "")

                    if (mRankName == "alt" and aRankName ~= "alt" and aRank < mRank)
                       or (string.find(aNote, "main", 1, true) and not string.find(mNote, "main", 1, true) and aLvl > (mLvl + 10)) then
                        table.insert(toDelete, altName)
                    end
                end
            end
        end
    end

    for _, k in ipairs(toDelete) do
        gdb.alts.altToMain[k] = nil
        if gdb.alts.updatedAt then
            gdb.alts.updatedAt[k] = nil
        end
        cleanedAny = true
        GLF:Debug(string.format("[AltManager] Sanitized corrupted/truncated alt entry: '%s'", k))
    end

    -- Clean accountCharacters of corrupted single-word keys if a fuller canonical name exists
    local guildKey = GLF:GetGuildKey()
    if GLF.db and GLF.db.accountCharacters and GLF.db.accountCharacters[guildKey] then
        local acct = GLF.db.accountCharacters[guildKey]
        local acctDelete = {}
        for charKey in pairs(acct) do
            local lowKey = string.lower(charKey)
            for otherKey in pairs(acct) do
                if otherKey ~= charKey and string.len(otherKey) > string.len(charKey) then
                    local firstOther = string.match(string.lower(otherKey), "^([^%s%-]+)")
                    if firstOther and lowKey == firstOther then
                        table.insert(acctDelete, charKey)
                        break
                    end
                end
            end
        end
        for _, k in ipairs(acctDelete) do
            acct[k] = nil
            cleanedAny = true
            GLF:Debug(string.format("[AltManager] Sanitized corrupted account character: '%s'", k))
        end
    end

    if cleanedAny then
        if GLF.Database and GLF.Database.TouchSyncState then
            GLF.Database:TouchSyncState("ALTS")
        end
        GLF:Emit("GLF_ALTS_UPDATED")
    end
end

-- ============================================================================
-- Guild Chat Member Hover Tooltip (Zero-Taint, Compatible with Prat/ElvUI)
-- ============================================================================
local hookedChatFrames = {}
local chatTooltipOwnedByGLF = false
local lastAppendedLink = nil
local fcfTempHooked = false

local function GetClassColorRGB(classToken)
    local c = classToken and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classToken]
    if c then
        return c.r or 1, c.g or 1, c.b or 1, c.colorStr
    end
    return 1, 1, 1, "ffffffff"
end

local function GetLocalizedClassName(classToken)
    if not classToken then return "" end
    if LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[classToken] then
        return LOCALIZED_CLASS_NAMES_MALE[classToken]
    end
    return classToken
end

local function OnChatHyperlinkEnter(chatFrame, link)
    if type(link) ~= "string" then return end
    if GLF.db and GLF.db.settings and GLF.db.settings.chatMemberTooltip == false then return end
    if not IsInGuild or not IsInGuild() then return end

    -- Strictly match player name hyperlinks (never interfere with item/spell/quest/achievement links)
    local playerName = string.match(link, "^player:([^:]+)")
    if not playerName or playerName == "" then return end

    local info = GLF.FindGuildMemberInfo and GLF:FindGuildMemberInfo(playerName)
    if not info then return end

    local L = GLF.L or {}
    local r, g, b = GetClassColorRGB(info.class)
    local shortName = GLF:ShortName(info.name or playerName)
    local classLabel = GetLocalizedClassName(info.class)
    local levelNum = tonumber(info.level) or 0

    -- Coexist safely with other chat tooltip addons:
    -- ONLY append if another addon ALREADY opened GameTooltip specifically for THIS chatFrame!
    -- If GameTooltip is hidden OR owned by something else (e.g. unit frame / fading corner tooltip),
    -- take clean ownership at the cursor so lines never stack across hovers.
    local owner = GameTooltip and GameTooltip.GetOwner and GameTooltip:GetOwner()
    local otherChatAddonActive = GameTooltip and GameTooltip:IsShown() and (owner == chatFrame) and (not chatTooltipOwnedByGLF)
    if otherChatAddonActive then
        if lastAppendedLink == link then return end
        lastAppendedLink = link
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cffE5B842Guild Ledger|r")
    else
        lastAppendedLink = nil
        chatTooltipOwnedByGLF = true
        GameTooltip:SetOwner(chatFrame, "ANCHOR_CURSOR")
        GameTooltip:ClearLines()
        GameTooltip:AddLine(shortName, r, g, b)
    end

    if levelNum > 0 then
        GameTooltip:AddLine(string.format(L["CHAT_TT_LEVEL_CLASS_FMT"] or "Level %d %s", levelNum, classLabel), r, g, b)
    elseif classLabel ~= "" then
        GameTooltip:AddLine(classLabel, r, g, b)
    end

    if info.rankName and info.rankName ~= "" then
        GameTooltip:AddDoubleLine(L["CHAT_TT_RANK"] or "Rank", info.rankName, 0.72, 0.76, 0.84, 0.90, 0.78, 0.35)
    end

    -- Main / Alt relationship from Guild Ledger AltTracker
    local gdb = EnsureAltsDB()
    if gdb and gdb.alts and gdb.alts.altToMain then
        local altKey = FindCanonicalKey(gdb.alts.altToMain, info.name or shortName)
        local mainName = altKey and gdb.alts.altToMain[altKey]
        if mainName and mainName ~= "" and not GLF:IsSamePlayer(mainName, info.name or shortName) then
            local mainInfo = GLF:FindGuildMemberInfo(mainName)
            local mr, mg, mb = GetClassColorRGB(mainInfo and mainInfo.class)
            GameTooltip:AddDoubleLine(L["CHAT_TT_MAIN"] or "Main", GLF:ShortName(mainName), 0.72, 0.76, 0.84, mr, mg, mb)
        else
            local alts = {}
            for aName, mName in pairs(gdb.alts.altToMain) do
                if mName and GLF:IsSamePlayer(mName, info.name or shortName) and not GLF:IsSamePlayer(aName, info.name or shortName) then
                    alts[#alts + 1] = GLF:ShortName(aName)
                end
            end
            if #alts > 0 then
                table.sort(alts)
                local displayAlts = {}
                for i = 1, math.min(3, #alts) do
                    displayAlts[i] = alts[i]
                end
                local altText = table.concat(displayAlts, ", ")
                if #alts > 3 then
                    altText = altText .. string.format(" (+%d)", #alts - 3)
                end
                GameTooltip:AddDoubleLine(L["CHAT_TT_ALTS"] or "Alts", altText, 0.72, 0.76, 0.84, 0.85, 0.88, 0.94)
            end
        end
    end

    -- Location & Online status
    if info.online then
        local zoneText = (info.zone and info.zone ~= "") and info.zone or (L["ONLINE"] or "Online")
        GameTooltip:AddDoubleLine(L["CHAT_TT_LOCATION"] or "Location", zoneText, 0.72, 0.76, 0.84, 0.22, 0.85, 0.46)
    else
        GameTooltip:AddDoubleLine(L["CHAT_TT_STATUS"] or "Status", L["OFFLINE"] or "Offline", 0.72, 0.76, 0.84, 0.55, 0.58, 0.64)
    end

    -- Public Note & Officer Note (only shown when non-empty / permitted)
    if info.note and info.note ~= "" then
        GameTooltip:AddLine(string.format("|cffA0AEC0%s:|r |cffE2E8F0%s|r", L["CHAT_TT_NOTE"] or "Note", info.note), 1, 1, 1, true)
    end
    if info.officerNote and info.officerNote ~= "" then
        GameTooltip:AddLine(string.format("|cff66CCFF%s:|r |cffE2E8F0%s|r", L["CHAT_TT_OFFICER_NOTE"] or "Officer Note", info.officerNote), 1, 1, 1, true)
    end

    GameTooltip:Show()
end

local function OnChatHyperlinkLeave()
    lastAppendedLink = nil
    if chatTooltipOwnedByGLF then
        chatTooltipOwnedByGLF = false
        if GameTooltip then
            GameTooltip:Hide()
        end
    end
end

local function HookChatFrameForTooltip(cf)
    if not cf or hookedChatFrames[cf] then return end
    if type(cf.HookScript) ~= "function" then return end
    hookedChatFrames[cf] = true
    cf:HookScript("OnHyperlinkEnter", OnChatHyperlinkEnter)
    cf:HookScript("OnHyperlinkLeave", OnChatHyperlinkLeave)
end

function AltManager:HookAllChatFramesForTooltips()
    local maxWindows = NUM_CHAT_WINDOWS or 10
    for i = 1, maxWindows do
        HookChatFrameForTooltip(_G["ChatFrame" .. i])
    end
    if not fcfTempHooked and type(FCF_OpenTemporaryWindow) == "function" then
        fcfTempHooked = true
        hooksecurefunc("FCF_OpenTemporaryWindow", function()
            local count = NUM_CHAT_WINDOWS or 10
            for i = 1, count + 10 do
                HookChatFrameForTooltip(_G["ChatFrame" .. i])
            end
        end)
    end
end

function AltManager:Init()
    GLF:RegisterGameEvent("PLAYER_ENTERING_WORLD", function()
        self:SanitizeAltsDatabase()
        self:HookAllChatFramesForTooltips()
        C_Timer.After(4, function()
            AltManager:RegisterCurrentCharacterAndSync()
        end)
    end)
    GLF:RegisterGameEvent("GUILD_ROSTER_UPDATE", function()
        AltManager:InvalidateGroupsCache()
    end)
    GLF:On("GLF_ALTS_UPDATED", function()
        AltManager:InvalidateGroupsCache()
    end)

    -- Battle.net friend status events for live cross-faction and unguilded presence
    local function OnBNetUpdate()
        AltManager:InvalidateGroupsCache()
        if GLF.UI and GLF.UI.AltTrackerView and GLF.UI.AltTrackerView.frame and GLF.UI.AltTrackerView.frame:IsShown() then
            GLF.UI.AltTrackerView:Refresh()
        end
    end
    GLF:RegisterGameEvent("BN_FRIEND_ACCOUNT_ONLINE", OnBNetUpdate)
    GLF:RegisterGameEvent("BN_FRIEND_ACCOUNT_OFFLINE", OnBNetUpdate)
    GLF:RegisterGameEvent("BN_FRIEND_INFO_CHANGED", OnBNetUpdate)
    GLF:RegisterGameEvent("BN_CUSTOM_MESSAGE_CHANGED", OnBNetUpdate)
end
