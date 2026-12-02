-- ============================================================================
-- Guild Ledger: Forever - Core/Database.lua
-- SavedVariables Schema, Multi-Guild Isolation, Pruning & State Revisions
-- ============================================================================

local _, GLF = ...

GLF.Database = {}

local function CreateDefaultGuildTable()
    return {
        syncState = {
            lastLedgerTxTime = 0,
            ledgerCount = 0,
            campaignRev = 0,
            raidsRev = 0,
            professionsRev = 0,
            ordersRev = 0,
            altsRev = 0,
            achievementsRev = 0,
            policyRev = 0,
            lastSyncTimestamp = 0,
            lastSyncPeer = "None",
        },
        policy = {
            rev = 0,
            updatedAt = 0,
            updatedBy = "",
            hash = "",
            rankMasks = {},
            userAllow = {},
            userDeny = {},
        },
        alts = {
            -- Keyed by canonical altName -> canonical mainName
            altToMain = {},
            -- Keyed by canonical altName -> serverTimestamp
            updatedAt = {},
        },
        analytics = {
            -- Keyed by UTC date string ("YYYY-MM-DD") -> table of shortName -> bitmask (24-bit hourly activity)
            days = {},
            lastSync = 0,
        },
        treasury = {
            activeCampaign = {
                id = "",
                title = "No Active Goal",
                description = "No guild savings goal is currently active. An Officer or the Guild Master can set a new goal.",
                goalCopper = 0,
                startTimestamp = 0,
                createdBy = "",
                creatorGUID = "",
                updatedAt = 0,
                isActive = false,
            },
            -- Keyed by deterministic txId
            transactions = {},
            -- Ordered sequence of the last 25 native bank log signatures for rolling-window deduplication
            lastBankSequence = {},
        },
        lfg = {
            -- Keyed by leaderName (Dungeon & Raid listings)
            groups = {},
            -- Keyed by leaderName (Battleground & World PvP listings)
            pvpGroups = {},
            -- Keyed by playerName
            soloQueue = {},
        },
        raids = {
            -- Keyed by playerName -> { level, class, onyxiaAttuned, updatedAt, instances = { [raidKey] = { id, progress, total, resetAt } } }
            memberLockouts = {},
            -- Keyed by eventId -> { id, raidKey, instanceName, size, scheduledAt, title, note, createdBy, updatedAt, signups = {} }
            events = {},
        },
        professions = {
            -- Keyed by playerName -> { class, updatedAt, skills = { [profName] = { rank, maxRank, recipes = { [spellID] = name }, cooldowns = {} } } }
            members = {},
            -- Keyed by orderId -> { id, itemName, spellID, profession, requester, matsProvided, tipCopper, note, status, claimedBy, createdAt, updatedAt }
            workOrders = {},
        },
        achievements = {
            rev = 0,
            completed = {}, -- Keyed by achId -> { completedAt, earnedBy }
            counters = {},  -- Keyed by counterKey -> number
            totalXP = 0,
            cachedLevel = 1,
        },
        questHelp = {
            -- Keyed by requester (canonical playerName) -> { requester, class, level, questID, questTitle, questLevel, isElite, suggestedGroup, zone, category, note, status, createdAt, updatedAt }
            activeRequests = {},
        },
        settings = {
            rankBadges = {}, -- Keyed by rankIndex (number) -> iconName (string)
            rankBadgesRev = 0,
        },
        remoteBank = {
            lastUpdated = 0,
            updatedBy = "Unknown",
            numTabs = 0,
            tabs = {},
        },
    }
end

local function MergeDefaults(target, defaults)
    for k, v in pairs(defaults) do
        if type(v) == "table" then
            if type(target[k]) ~= "table" then
                target[k] = {}
            end
            MergeDefaults(target[k], v)
        elseif target[k] == nil then
            target[k] = v
        end
    end
end

function GLF:InitDatabase()
    if type(_G.GuildLedgerForeverDB) ~= "table" then
        _G.GuildLedgerForeverDB = {}
    end

    self.db = _G.GuildLedgerForeverDB
    self.db.schemaVersion = self.db.schemaVersion or 1
    self.db.factionrealm = self.db.factionrealm or {}
    self.db.factionrealm.inspectedGear = self.db.factionrealm.inspectedGear or {}
    self.db.inspectedGear = self.db.factionrealm.inspectedGear
    self.db.factionrealm.scheduledRuns = self.db.factionrealm.scheduledRuns or {}
    self.db.scheduledRuns = self.db.factionrealm.scheduledRuns
    self.db.settings = self.db.settings or {}
    if self.db.settings.debugMode == nil then self.db.settings.debugMode = false end
    if self.db.settings.minimapAngle == nil then self.db.settings.minimapAngle = 215 end
    if self.db.settings.whisperFallbackEnabled == nil then self.db.settings.whisperFallbackEnabled = true end
    if self.db.settings.soundAlerts == nil then self.db.settings.soundAlerts = true end
    if self.db.settings.lfgToastEnabled == nil then self.db.settings.lfgToastEnabled = true end
    if self.db.settings.lfgSoundChoice == nil then self.db.settings.lfgSoundChoice = "TELL_MESSAGE" end
    if self.db.settings.questHelpToastEnabled == nil then self.db.settings.questHelpToastEnabled = true end
    if self.db.settings.chatBadgeEnabled == nil then self.db.settings.chatBadgeEnabled = true end
    if self.db.settings.achievementSoundEnabled == nil then self.db.settings.achievementSoundEnabled = true end
    if self.db.settings.achievementToastEnabled == nil then self.db.settings.achievementToastEnabled = true end
    if self.db.settings.achievementSoundChoice == nil then self.db.settings.achievementSoundChoice = "LEVEL_UP" end
    if self.db.settings.allowLayerHopHelp == nil then self.db.settings.allowLayerHopHelp = true end
    if self.db.settings.dropLegacyPackets == nil then self.db.settings.dropLegacyPackets = true end
    if self.db.settings.locationSharing == nil then self.db.settings.locationSharing = true end
    if self.db.settings.showMapPins == nil then self.db.settings.showMapPins = true end
    if self.db.settings.showMapDungeons == nil then self.db.settings.showMapDungeons = true end
    if self.db.settings.showMapFlightNodes == nil then self.db.settings.showMapFlightNodes = true end
    if self.db.settings.showMapFlightNodesKnown == nil then self.db.settings.showMapFlightNodesKnown = self.db.settings.showMapFlightNodes end
    if self.db.settings.showMapFlightNodesUnknown == nil then self.db.settings.showMapFlightNodesUnknown = self.db.settings.showMapFlightNodes end
    if self.db.settings.enableFlightHUD == nil then self.db.settings.enableFlightHUD = true end
    if self.db.settings.navEnabled == nil then self.db.settings.navEnabled = true end
    if self.db.settings.navAutoPin == nil then self.db.settings.navAutoPin = true end
    if self.db.settings.navWayCommand == nil then self.db.settings.navWayCommand = true end
    if self.db.settings.navUseTeleports == nil then self.db.settings.navUseTeleports = true end
    if self.db.settings.navShowWorldMapLine == nil then self.db.settings.navShowWorldMapLine = true end
    if self.db.settings.navShowMinimapLine == nil then self.db.settings.navShowMinimapLine = true end
    if self.db.settings.navTaxiHighlight == nil then self.db.settings.navTaxiHighlight = true end
    if self.db.settings.tramMinimapTracks == nil then self.db.settings.tramMinimapTracks = true end
    if self.db.settings.tramPlatformPill == nil then self.db.settings.tramPlatformPill = true end
    if self.db.settings.helpAutoGpsOnAssist == nil then self.db.settings.helpAutoGpsOnAssist = true end
    if self.db.settings.showWorldMapTransitBtns == nil then self.db.settings.showWorldMapTransitBtns = true end
    self.db.addonUsers = self.db.addonUsers or {}
    self.db.addonUserVersions = self.db.addonUserVersions or {}
    -- Cleanup any legacy bogus 1.4.0 version entries that were falsely seeded
    for k, v in pairs(self.db.addonUserVersions) do
        if v == "1.4.0" then
            self.db.addonUserVersions[k] = nil
        end
    end
    self.addonUserVersions = self.addonUserVersions or {}
    for k, v in pairs(self.db.addonUserVersions) do
        self.addonUserVersions[k] = v
    end
    self.db.guilds = self.db.guilds or {}
    self.db.accountCharacters = self.db.accountCharacters or {}

    -- Restore or auto-clear persisted Major Version Sunset Lock (e.g. 1.7.5 -> 2.0.0)
    if self.db.majorUpdateRequired and self.GetMajorVersion then
        if self:GetMajorVersion(self.version) < self:GetMajorVersion(self.db.majorUpdateRequired) then
            self.majorUpdateLocked = true
            self.majorUpdateVersion = self.db.majorUpdateRequired
        else
            self.db.majorUpdateRequired = nil
            self.majorUpdateLocked = false
            self.majorUpdateVersion = nil
        end
    end

    -- Clean up any accidentally registered guild keys as character names in accountCharacters
    for charKey in pairs(self.db.accountCharacters) do
        if string.sub(charKey, 1, 1) == "-" or (self.db.guilds and self.db.guilds[charKey]) then
            self.db.accountCharacters[charKey] = nil
        end
    end

    self.db.accountMain = self.db.accountMain or {}
    self.db.accountGuilds = self.db.accountGuilds or {}
    self.db.pendingAltLinks = self.db.pendingAltLinks or {}
    self.db.dismissedAltToast = self.db.dismissedAltToast or {}

    -- Prune ghost guilds with invalid or empty realm/guildName
    for gKey, gData in pairs(self.db.accountGuilds) do
        if type(gData) ~= "table"
            or not gData.realm or gData.realm == "" or gData.realm == "Unknown"
            or not gData.guildName or gData.guildName == ""
            or gData.guildName == "Pending-LocalGuild" or gData.guildName == "Solo-LocalGuild" then
            self.db.accountGuilds[gKey] = nil
        end
    end

    self.db.charSetupDone = self.db.charSetupDone or {}
    self.db.pendingExternalAlts = self.db.pendingExternalAlts or {}
    self.db.globalRecipeReagents = self.db.globalRecipeReagents or {}
    self.db.global = self.db.global or {}
    if not self.db.global.language then
        local isHunAddon = (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("World of HunCraft"))
            or (IsAddOnLoaded and IsAddOnLoaded("World of HunCraft"))
        local clientLocale = (GetLocale and GetLocale()) or "enUS"
        if isHunAddon or clientLocale == "huHU" then
            self.db.global.language = "huHU"
        else
            self.db.global.language = "enUS"
        end
    end
    if self.SetLocale then
        self:SetLocale(self.db.global.language)
    end

    self.Database:PruneStaleAddonUsers()
    self.Database:MigrateAndRepairGuildKeys()
    self.Database:UpdateCurrentAccountCharacter()
    self.Database:RefreshGuildContext()
end

function GLF.Database:UpdateCurrentAccountCharacter()
    if not GLF.db then return end
    GLF.db.accountCharacters = GLF.db.accountCharacters or {}

    local myShort = GLF:GetPlayerShortName()
    if not myShort or myShort == "" or myShort == "Unknown" or myShort == "Player" then
        return
    end

    local gName = GetGuildInfo("player")
    local _, myClass = UnitClass("player")
    local rName = GetRealmName()
    if not rName or rName == "" then
        rName = (GLF.GetCleanRealmName and GLF:GetCleanRealmName()) or "Forever"
    end
    local rSet = GLF:GetRuleset(rName)

    -- If a single-word truncated key existed (e.g. "Imma" when full name is "Imma Gankyou"), remove it
    local firstName = string.match(myShort, "^([^%s%-]+)")
    if firstName and firstName ~= myShort and GLF.db.accountCharacters[firstName] then
        GLF.db.accountCharacters[firstName] = nil
    end

    local existing = GLF.db.accountCharacters[myShort] or {}
    -- If gName is nil (e.g. server hasn't sent guild data yet at startup), preserve previously known guildName
    if not gName or gName == "" then
        gName = existing.guildName
    end

    local _, myRace = UnitRace("player")
    local myFaction = (UnitFactionGroup and UnitFactionGroup("player")) or "Alliance"

    GLF.db.accountCharacters[myShort] = {
        name = myShort,
        guildName = gName,
        class = myClass or existing.class or "WARRIOR",
        level = UnitLevel("player") or existing.level or 1,
        race = myRace or existing.race,
        faction = myFaction or existing.faction,
        realm = rName,
        ruleset = rSet,
        lastSeen = GetServerTime(),
    }

    -- If currently in a valid guild, register/update in accountGuilds
    if gName and gName ~= "" and gName ~= "Pending-LocalGuild" and gName ~= "Solo-LocalGuild" then
        GLF.db.accountGuilds = GLF.db.accountGuilds or {}
        local gKey = gName .. "-" .. rName
        if not GLF.db.accountGuilds[gKey] then
            GLF.db.accountGuilds[gKey] = {
                guildName = gName,
                realm = rName,
                faction = myFaction,
                mainName = nil,
                inviters = {},
            }
        else
            if myFaction and not GLF.db.accountGuilds[gKey].faction then
                GLF.db.accountGuilds[gKey].faction = myFaction
            end
        end
        if GLF.db.accountMain then
            local m = GLF.db.accountMain[gKey] or GLF.db.accountMain[rName .. "-" .. gName] or GLF.db.accountMain[gName]
            if m and m ~= "" then
                GLF.db.accountGuilds[gKey].mainName = m
            end
        end
    end
end

function GLF.Database:MigrateAndRepairGuildKeys()
    if not GLF.db or not GLF.db.guilds then return end

    local currentKey = GLF:GetGuildKey()
    local myRealm = GLF:GetCleanRealmName()

    for k, gData in pairs(GLF.db.guilds) do
        -- Look for malformed keys starting with '-' (e.g. '-Old Boys')
        if string.sub(k, 1, 1) == "-" and k ~= currentKey then
            local gName = string.match(k, "^%-(.+)$")
            if gName and gName ~= "" then
                -- Target key preference: exact match from current guild or realm prefix
                local targetKey = (myRealm .. "-" .. gName)
                if not GLF.db.guilds[targetKey] then
                    -- Search for an existing non-corrupted key ending with '-' .. gName
                    for candKey in pairs(GLF.db.guilds) do
                        if candKey ~= k and string.find(candKey, "-" .. gName, 1, true) then
                            targetKey = candKey
                            break
                        end
                    end
                end

                local targetG = GLF.db.guilds[targetKey]
                if not targetG then
                    targetG = CreateDefaultGuildTable()
                    GLF.db.guilds[targetKey] = targetG
                end

                -- 1. Merge Treasury Transactions
                if gData.treasury and gData.treasury.transactions then
                    targetG.treasury = targetG.treasury or {}
                    targetG.treasury.transactions = targetG.treasury.transactions or {}
                    for txId, tx in pairs(gData.treasury.transactions) do
                        if not targetG.treasury.transactions[txId] then
                            targetG.treasury.transactions[txId] = tx
                        end
                    end
                end

                -- 2. Merge Profession Crafters & Recipes
                if gData.professions and gData.professions.members then
                    targetG.professions = targetG.professions or {}
                    targetG.professions.members = targetG.professions.members or {}
                    for mName, mData in pairs(gData.professions.members) do
                        if not targetG.professions.members[mName] then
                            targetG.professions.members[mName] = mData
                        elseif mData.skills then
                            targetG.professions.members[mName].skills = targetG.professions.members[mName].skills or {}
                            for pName, pSkill in pairs(mData.skills) do
                                if not targetG.professions.members[mName].skills[pName] then
                                    targetG.professions.members[mName].skills[pName] = pSkill
                                end
                            end
                        end
                    end
                end

                -- 3. Merge Alt Mappings
                if gData.alts and gData.alts.altToMain then
                    targetG.alts = targetG.alts or {}
                    targetG.alts.altToMain = targetG.alts.altToMain or {}
                    targetG.alts.updatedAt = targetG.alts.updatedAt or {}
                    for aName, mName in pairs(gData.alts.altToMain) do
                        if not targetG.alts.altToMain[aName] then
                            targetG.alts.altToMain[aName] = mName
                            targetG.alts.updatedAt[aName] = (gData.alts.updatedAt and gData.alts.updatedAt[aName]) or GetServerTime()
                        end
                    end
                end

                -- 4. Merge Achievements
                if gData.achievements and gData.achievements.completed then
                    targetG.achievements = targetG.achievements or {}
                    targetG.achievements.completed = targetG.achievements.completed or {}
                    for achId, achData in pairs(gData.achievements.completed) do
                        if not targetG.achievements.completed[achId] then
                            targetG.achievements.completed[achId] = achData
                        end
                    end
                end

                -- Purge corrupted legacy key
                GLF.db.guilds[k] = nil
                GLF:Debug(string.format("Successfully merged corrupted guild key [%s] into [%s]", k, targetKey))
            end
        end
    end
end

function GLF.Database:RefreshGuildContext()
    self:MigrateAndRepairGuildKeys()
    local key = GLF:GetGuildKey()
    if not GLF.db.guilds[key] then
        GLF.db.guilds[key] = CreateDefaultGuildTable()
    else
        MergeDefaults(GLF.db.guilds[key], CreateDefaultGuildTable())
    end
    GLF.guildDB = GLF.db.guilds[key]
    GLF.currentGuildKey = key

    -- Clean up legacy dummy 1000g phantom campaigns and stamp master developer credentials
    local camp = GLF.guildDB and GLF.guildDB.treasury and GLF.guildDB.treasury.activeCampaign
    if camp then
        if camp.createdBy == "Guild" or camp.updatedAt == 0 or (camp.goalCopper == 1000 * 10000 and camp.id == "camp_default") then
            camp.id = ""
            camp.title = "No Active Goal"
            camp.description = "No guild savings goal is currently active. An Officer or the Guild Master can set a new goal."
            camp.goalCopper = 0
            camp.updatedAt = 0
            camp.isActive = false
            camp.createdBy = ""
            camp.creatorGUID = ""
        elseif camp.updatedAt > 0 and (not camp.creatorGUID or camp.creatorGUID == "") then
            local myGUID = UnitGUID("player")
            if myGUID and GLF.MASTER_DEVELOPER_GUIDS and GLF.MASTER_DEVELOPER_GUIDS[myGUID] then
                camp.creatorGUID = myGUID
            end
        end
    end

    if not GLF.guildDB.questHelp then
        GLF.guildDB.questHelp = { activeRequests = {} }
    end
    if not GLF.guildDB.analytics then
        GLF.guildDB.analytics = { days = {}, lastSync = 0 }
    end
    if GLF.guildDB.syncState and GLF.guildDB.syncState.questHelpRev == nil then
        GLF.guildDB.syncState.questHelpRev = 0
    end

    return GLF.guildDB
end

function GLF:GetGuildDB()
    if not self.guildDB or (IsInGuild() and self.currentGuildKey == "Pending-LocalGuild") then
        self.Database:RefreshGuildContext()
    end
    return self.guildDB
end

-- Update sync state metadata whenever local data changes
function GLF.Database:TouchSyncState(domain, peerName)
    local gdb = GLF:GetGuildDB()
    local now = GetServerTime()
    gdb.syncState.lastSyncTimestamp = now
    if peerName then
        gdb.syncState.lastSyncPeer = peerName
    end

    -- If domain is nil (passive packet metadata touch), do NOT loop tables or trigger UI redraws!
    if not domain then
        return
    end

    if domain == "TREASURY" then
        local count = 0
        local latest = gdb.syncState.lastLedgerTxTime or 0
        for _, tx in pairs(gdb.treasury.transactions) do
            count = count + 1
            if (tx.timestamp or 0) > latest then
                latest = tx.timestamp
            end
        end
        gdb.syncState.ledgerCount = count
        gdb.syncState.lastLedgerTxTime = latest
    elseif domain == "CAMPAIGN" then
        gdb.syncState.campaignRev = gdb.treasury.activeCampaign.updatedAt or now
    elseif domain == "RAIDS" then
        gdb.syncState.raidsRev = now
    elseif domain == "PROFESSIONS" then
        gdb.syncState.professionsRev = now
    elseif domain == "ORDERS" then
        local maxOrderRev = 0
        if gdb.professions and gdb.professions.workOrders then
            for _, ord in pairs(gdb.professions.workOrders) do
                local ts = ord.updatedAt or ord.createdAt or 0
                if ts > maxOrderRev then
                    maxOrderRev = ts
                end
            end
        end
        gdb.syncState.ordersRev = (maxOrderRev > 0 and maxOrderRev) or now
    elseif domain == "ALTS" then
        local maxAltRev = 0
        if gdb.alts and gdb.alts.updatedAt then
            for _, ts in pairs(gdb.alts.updatedAt) do
                local tNum = tonumber(ts) or 0
                if tNum > maxAltRev then
                    maxAltRev = tNum
                end
            end
        end
        gdb.syncState.altsRev = maxAltRev
    end

    GLF:Emit("GLF_SYNC_STATE_CHANGED", domain)
end

-- Automatically prunes expired (>45 days inactive) member lockout & profession caches in 1000-member guilds
-- so SavedVariables remain compact and fast on login / reload.
function GLF.Database:PruneLargeGuildData()
    local gdb = GLF:GetGuildDB()
    if not gdb then return end
    local cutoff = GetServerTime() - (45 * 86400)

    if gdb.raids and gdb.raids.memberLockouts then
        for playerName, rec in pairs(gdb.raids.memberLockouts) do
            if (rec.updatedAt or 0) > 0 and (rec.updatedAt or 0) < cutoff then
                gdb.raids.memberLockouts[playerName] = nil
            end
        end
    end

    if gdb.professions and gdb.professions.members then
        local count = 0
        for _ in pairs(gdb.professions.members) do count = count + 1 end
        if count > 450 then
            for playerName, rec in pairs(gdb.professions.members) do
                if (rec.updatedAt or 0) > 0 and (rec.updatedAt or 0) < cutoff then
                    gdb.professions.members[playerName] = nil
                end
            end
        end
    end

    self:PruneStaleAddonUsers()
    self:PruneStaleInspectedGear()
end

function GLF.Database:PruneStaleInspectedGear()
    if not GLF.db then return end
    local store = GLF.db.factionrealm and GLF.db.factionrealm.inspectedGear
    if not store then return end

    local now = GetServerTime()
    if not now or now <= 0 then now = time() end

    -- 1. Prune records older than 30 days
    local maxAge = 30 * 86400
    for charName, entry in pairs(store) do
        local updated = (entry and entry.updatedAt) or 0
        if (now - updated) > maxAge then
            store[charName] = nil
            GLF:Debug("[Database] Pruned expired inspectedGear record (>30d): " .. tostring(charName))
        end
    end

    -- 2. Strictly Gated Guild-Leaver Pruning
    -- Must be in guild, and guild roster MUST be loaded (count > 0)
    -- This strictly prevents deleting data on cold login before roster is received!
    if not IsInGuild() then return end
    local numGuildMembers = (GetNumGuildMembers and GetNumGuildMembers()) or 0
    if numGuildMembers <= 0 then return end

    local rMap = GLF.GetAllGuildRosterMap and GLF:GetAllGuildRosterMap()
    if not rMap or not next(rMap) then return end

    local myShort = GLF:GetPlayerShortName()
    for charName, _ in pairs(store) do
        local clean = GLF:ShortName(charName)
        if not GLF:IsSamePlayer(clean, myShort) then
            local inRoster = rMap[charName] or rMap[clean] or (GLF.RosterShortToFull and GLF.RosterShortToFull[string.lower(clean)])
            if not inRoster then
                store[charName] = nil
                GLF:Debug("[Database] Pruned guild leaver from inspectedGear: " .. tostring(charName))
            end
        end
    end
end

function GLF.Database:PruneStaleAddonUsers()
    if not GLF.db then return end
    local now = GetServerTime()
    local maxAge = 86400 * 14 -- 14 days retention aligned with 14-day Adoption KPI

    if GLF.db.addonUsers then
        for name, ts in pairs(GLF.db.addonUsers) do
            if name == "altToMain" or name == "updatedAt" or string.sub(name, 1, 1) == "-" then
                GLF.db.addonUsers[name] = nil
                if GLF.db.addonUserVersions then GLF.db.addonUserVersions[name] = nil end
            elseif type(ts) ~= "number" or (now - ts) > maxAge then
                GLF.db.addonUsers[name] = nil
                if GLF.db.addonUserVersions then GLF.db.addonUserVersions[name] = nil end
            end
        end
    end
end
