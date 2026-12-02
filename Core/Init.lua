-- ============================================================================
-- Guild Ledger: Forever - Core/Init.lua
-- Interface: 16001 (WoW: Forever 1.60.1 Modern/Mainline Engine Compatibility)
-- ============================================================================

local ADDON_NAME, GLF = ...
_G["GuildLedgerForever"] = GLF
_G["GLF"] = GLF

GLF.name = ADDON_NAME
local tocVersion = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version"))
    or (GetAddOnMetadata and GetAddOnMetadata(ADDON_NAME, "Version"))
GLF.version = (tocVersion and tocVersion ~= "" and tocVersion) or "1.7.5"
GLF.interfaceVersion = select(4, GetBuildInfo()) or 16001
GLF.isForeverClient = (GLF.interfaceVersion == 16001)

-- Module & View Registries
GLF.Modules = {}
GLF.Views = {}
GLF.Data = {}
GLF.UI = {}

-- Internal Event Bus (Observer Pattern for decoupled modules & UI)
local eventHandlers = {}
local gameEventFrame = CreateFrame("Frame", "GuildLedgerForeverEventFrame")
local gameEventCallbacks = {}

function GLF:RegisterModule(name, moduleTable)
    self.Modules[name] = moduleTable
    return moduleTable
end

function GLF:GetModule(name)
    return self.Modules[name]
end

-- Custom Internal Events (e.g., "GLF_LEDGER_UPDATED", "GLF_SYNC_STATE_CHANGED")
function GLF:On(event, callback)
    if not eventHandlers[event] then
        eventHandlers[event] = {}
    end
    table.insert(eventHandlers[event], callback)
end
GLF.RegisterCallback = GLF.On

function GLF:Emit(event, ...)
    local list = eventHandlers[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then
            self:Debug("Event Error [" .. tostring(event) .. "]: " .. tostring(err))
        end
    end
end

function GLF:GetLocalizedProfession(profName)
    if not profName or profName == "" then return "" end
    local L = self.L or {}
    local pLow = string.lower(strtrim(tostring(profName)))
    if pLow == "alchemy" or pLow == "alkímia" then
        return L["PROF_FILTER_ALCHEMY"] or "Alchemy"
    elseif pLow == "blacksmithing" or pLow == "kovács" or pLow == "kovácsmesterség" then
        return L["PROF_FILTER_SMITH"] or "Blacksmithing"
    elseif pLow == "enchanting" or pLow == "enchant" or pLow == "elbűvölés" then
        return L["PROF_FILTER_ENCHANT"] or "Enchanting"
    elseif pLow == "engineering" or pLow == "mérnök" or pLow == "mérnökség" then
        return L["PROF_FILTER_ENGINEER"] or "Engineering"
    elseif pLow == "leatherworking" or pLow == "bőrös" or pLow == "bőrművesség" then
        return L["PROF_FILTER_LEATHER"] or "Leatherworking"
    elseif pLow == "tailoring" or pLow == "szabó" or pLow == "szabászat" then
        return L["PROF_FILTER_TAILOR"] or "Tailoring"
    elseif pLow == "mining" or pLow == "bányászat" then
        return L["PROF_MINING"] or "Mining"
    elseif pLow == "herbalism" or pLow == "gyógynövény" or pLow == "gyógynövénygyűjtés" then
        return L["PROF_HERBALISM"] or "Herbalism"
    elseif pLow == "skinning" or pLow == "nyúzás" then
        return L["PROF_SKINNING"] or "Skinning"
    elseif pLow == "cooking" or pLow == "főzés" then
        return L["PROF_COOKING"] or "Cooking"
    elseif pLow == "first aid" or pLow == "elsősegély" then
        return L["PROF_FIRST_AID"] or "First Aid"
    elseif pLow == "fishing" or pLow == "horgászat" then
        return L["PROF_FISHING"] or "Fishing"
    end
    return tostring(profName)
end

-- ============================================================================
-- Sound Preset Catalog & Player
-- Provides 20 distinct, verified built-in WoW SoundKits for LFG, Help & Achievement alerts
-- ============================================================================
GLF.SOUND_PRESETS = {
    { key = "TELL_MESSAGE",        name = "Whisper / Tell (Default)", id = 3081,  soundKit = "TELL_MESSAGE" },
    { key = "LEVEL_UP",            name = "Level Up Fanfare",         id = 888,   soundKit = "LEVELUP" },
    { key = "RAID_WARNING",        name = "Raid Warning Horn",        id = 8959,  soundKit = "RAID_WARNING" },
    { key = "READY_CHECK",         name = "Ready Check Chime",        id = 8960,  soundKit = "READY_CHECK" },
    { key = "QUEST_COMPLETE",      name = "Quest Completion Fanfare", id = 618,   soundKit = "IG_QUEST_COMPLETION" },
    { key = "AUCTION_WINDOW_OPEN", name = "Auction Bell / Register",  id = 5274,  soundKit = "AUCTION_WINDOW_OPEN" },
    { key = "MAP_PING",            name = "Minimap Ping",             id = 3175,  soundKit = "MAP_PING" },
    { key = "LOOT_ROLL",           name = "Loot Coins / Roll",        id = 120,   soundKit = "LOOT_WINDOW_COIN_SOUND" },
    { key = "PVP_FLAG_TAKEN",      name = "Battleground Horn",        id = 8232,  soundKit = "PVP_FLAG_TAKEN" },
    { key = "ALARM_CLOCK",         name = "Alarm Bell / Gong",        id = 12867, soundKit = "ALARM_CLOCK_WARNING_3" },
    { key = "PVP_THROUGH_QUEUE",   name = "War Drums / Queue Ready",  id = 8459,  soundKit = "PVP_THROUGH_QUEUE" },
    { key = "GROUP_JOIN",          name = "Party Invite Chime",       id = 880,   soundKit = "IG_PLAYER_INVITE" },
    { key = "TUTORIAL_POPUP",      name = "Notification Bell",        id = 7355,  soundKit = "TUTORIAL_POPUP" },
    { key = "MONEY_FRAME",         name = "Gold Coins Jingle",        id = 895,   soundKit = "MONEY_FRAME_OPEN" },
    { key = "LOOT_OPEN",           name = "Treasure Chest Open",      id = 1264,  soundKit = "IG_LOOT_OPEN" },
    { key = "ACHIEVEMENT_BELL",    name = "Achievement Chime",        id = 12891, soundKit = "ACHIEVEMENT_MENU_OPEN" },
    { key = "PVP_VICTORY_ALLIANCE",name = "Alliance Victory Fanfare", id = 8455,  soundKit = "PVP_VICTORY_ALLIANCE" },
    { key = "PVP_VICTORY_HORDE",   name = "Horde Victory Fanfare",    id = 8454,  soundKit = "PVP_VICTORY_HORDE" },
    { key = "QUEST_ADDED",         name = "Quest Accepted",           id = 875,   soundKit = "IG_QUEST_LOG_OPEN" },
    { key = "LFG_REWARDS",         name = "Dungeon Reward Fanfare",   id = 17316, soundKit = "LFG_REWARDS" },
}

function GLF:PlayLFGSound(overrideKey)
    if not overrideKey and (not self.db or not self.db.settings or not self.db.settings.soundAlerts) then
        return
    end
    local choice = overrideKey or (self.db and self.db.settings and self.db.settings.lfgSoundChoice) or "TELL_MESSAGE"
    local soundObj = nil
    for _, s in ipairs(self.SOUND_PRESETS) do
        if s.key == choice then
            soundObj = s
            break
        end
    end
    if not soundObj then soundObj = self.SOUND_PRESETS[1] end

    if PlaySound then
        local kitId = SOUNDKIT and soundObj.soundKit and SOUNDKIT[soundObj.soundKit]
        local ok = pcall(PlaySound, kitId or soundObj.id)
        if not ok then
            pcall(PlaySound, soundObj.id)
        end
    end
end

-- ============================================================================
-- Semantic Version Comparison & P2P Update Notification
-- ============================================================================
function GLF:CompareVersions(v1, v2)
    if not v1 or not v2 then return 0 end
    local function parseVer(v)
        local clean = string.gsub(tostring(v), "[^0-9%.]", "")
        local parts = {}
        for num in string.gmatch(clean, "(%d+)") do
            table.insert(parts, tonumber(num) or 0)
        end
        while #parts < 3 do table.insert(parts, 0) end
        return parts
    end
    local p1 = parseVer(v1)
    local p2 = parseVer(v2)
    for i = 1, math.max(#p1, #p2) do
        local n1 = p1[i] or 0
        local n2 = p2[i] or 0
        if n1 > n2 then return 1 end
        if n1 < n2 then return -1 end
    end
    return 0
end

function GLF:GetMajorVersion(v)
    if not v or v == "" then return 0 end
    local clean = string.gsub(tostring(v), "[^0-9%.]", "")
    local major = string.match(clean, "^(%d+)")
    return tonumber(major) or 0
end

function GLF:IsMajorUpdateLocked()
    if self._sunsetPreviewMode then
        return true, "2.0.0"
    end
    local req = self.majorUpdateVersion or (self.db and self.db.majorUpdateRequired)
    if not req or req == "" then return false, nil end
    if self:GetMajorVersion(self.version) >= self:GetMajorVersion(req) then
        self.majorUpdateLocked = false
        self.majorUpdateVersion = nil
        if self.db then self.db.majorUpdateRequired = nil end
        return false, nil
    end
    return (self.majorUpdateLocked == true), req
end

local majorUpdateVotes = {} -- [majorNum] = { [lowerSender] = true }

function GLF:CheckForUpdateNotification(newVersion, sender)
    if not newVersion or newVersion == "" then return end

    -- Ignore development builds, test versions, and dev suites from triggering public update notices
    local lower = string.lower(newVersion)
    if string.find(lower, "dev", 1, true) or string.find(lower, "test", 1, true) or string.find(lower, "beta", 1, true) then
        return
    end

    if self:CompareVersions(newVersion, self.version) > 0 then
        local myMajor = self:GetMajorVersion(self.version)
        local newMajor = self:GetMajorVersion(newVersion)

        -- Major Version Sunset Lock (e.g. 1.7.5 -> 2.0.0):
        -- Verified via GM/Officer OR 3+ distinct guild peers to prevent single-peer spoofing.
        if newMajor > myMajor and newMajor >= 2 then
            local isVerified = (sender and self.IsNameOfficerOrGM and self:IsNameOfficerOrGM(sender)) or false
            if not isVerified and sender and sender ~= "" then
                local lowSender = string.lower((self.ShortName and self:ShortName(sender)) or sender)
                majorUpdateVotes[newMajor] = majorUpdateVotes[newMajor] or {}
                majorUpdateVotes[newMajor][lowSender] = true
                local count = 0
                for _ in pairs(majorUpdateVotes[newMajor]) do count = count + 1 end
                if count >= 3 then
                    isVerified = true
                end
            end

            if isVerified and not self.majorUpdateLocked then
                self.majorUpdateLocked = true
                self.majorUpdateVersion = newVersion
                if self.db then
                    self.db.majorUpdateRequired = newVersion
                end
                if self.UI and self.UI.UpdateMajorUpdateLockOverlay then
                    self.UI:UpdateMajorUpdateLockOverlay()
                end
                if not self._chatMajorLockNotified then
                    self._chatMajorLockNotified = true
                    C_Timer.After(4, function()
                        self:Print(string.format("|cffFFD700Major Update Required!|r Guild Ledger |cffFFD700v%s|r is now active in your guild. Please update on CurseForge (Current: v%s).", newVersion, self.version))
                    end)
                end
            end
        end

        local isHigher = (not self.latestKnownVersion) or (self:CompareVersions(newVersion, self.latestKnownVersion) > 0)
        if isHigher then
            self.latestKnownVersion = newVersion
            self.hasUpdateAvailable = true

            if self.UI and self.UI.UpdateHeaderUpdateTab then
                self.UI:UpdateHeaderUpdateTab(newVersion)
            end

            if not self._chatUpdateNotified and not self.majorUpdateLocked then
                self._chatUpdateNotified = true
                C_Timer.After(4, function()
                    self:Print(string.format("|cff38D975Update Available!|r Newer version |cffFFD700v%s|r is available on CurseForge (Current: v%s).", newVersion, self.version))
                end)
            end
        end
    end
end

-- ============================================================================
-- Addon Peer Discovery & Tracking (Powers the Chat Golden Crest Badge & Directory)
-- ============================================================================
function GLF:RegisterAddonUser(name, version)
    if not name or name == "" then return end
    local cleanName = self:ShortName(name)
    local cName = self.CanonicalMemberName and self:CanonicalMemberName(cleanName) or cleanName
    local now = GetServerTime()
    local isNewUser = (not self.addonUsers) or ((not self.addonUsers[cName]) and (not self.addonUsers[cleanName]))
    self.addonUsers = self.addonUsers or {}
    self.addonUsers[cName] = now
    self.addonUsers[cleanName] = now
    self.addonUsers[string.lower(cName)] = now
    self.addonUsers[string.lower(cleanName)] = now

    self.addonUserVersions = self.addonUserVersions or {}
    if version and version ~= "" then
        self.addonUserVersions[cName] = version
        self.addonUserVersions[cleanName] = version
        self.addonUserVersions[string.lower(cName)] = version
        self.addonUserVersions[string.lower(cleanName)] = version
        self:CheckForUpdateNotification(version, cleanName)
        if self.db then
            self.db.addonUserVersions = self.db.addonUserVersions or {}
            self.db.addonUserVersions[cName] = version
            self.db.addonUserVersions[cleanName] = version
        end
    else
        -- If no version was passed in this call, DO NOT overwrite with 1.4.0!
        -- Instead, restore their true version from SavedVariables if known
        local saved = (self.addonUserVersions[cName] or self.addonUserVersions[cleanName])
        if (not saved or saved == "" or saved == "1.4.0") and self.db and self.db.addonUserVersions then
            saved = self.db.addonUserVersions[cName] or self.db.addonUserVersions[cleanName]
        end
        if saved and saved ~= "" and saved ~= "1.4.0" then
            self.addonUserVersions[cName] = saved
            self.addonUserVersions[cleanName] = saved
        end
    end

    if self.db then
        self.db.addonUsers = self.db.addonUsers or {}
        self.db.addonUsers[cName] = now
        self.db.addonUsers[cleanName] = now

        self.db.addonUserFirstSeen = self.db.addonUserFirstSeen or {}
        if not self.db.addonUserFirstSeen[cleanName] then
            self.db.addonUserFirstSeen[cleanName] = now
        end
        if not self.db.addonUserFirstSeen[cName] then
            self.db.addonUserFirstSeen[cName] = now
        end
    end

    if isNewUser and self.RefreshPlayerChatBadge then
        self:RefreshPlayerChatBadge(cleanName)
        if cleanName ~= cName then
            self:RefreshPlayerChatBadge(cName)
        end
    end
end

function GLF:GetAddonUserVersion(name)
    if not name or name == "" then return nil end
    local cleanName = self:ShortName(name)
    local myName = self:ShortName(self:GetPlayerShortName())
    if self:IsSamePlayer(cleanName, myName) then
        return self.version or "1.7.5"
    end
    local cName = self.CanonicalMemberName and self:CanonicalMemberName(cleanName) or cleanName

    -- 1. Check runtime session cache first
    local runtimeVer = self.addonUserVersions and (self.addonUserVersions[cName] or self.addonUserVersions[cleanName])
    if runtimeVer and runtimeVer ~= "" and runtimeVer ~= "1.4.0" then
        return runtimeVer
    end

    -- 2. Check persistent SavedVariables database
    local dbVer = self.db and self.db.addonUserVersions and (self.db.addonUserVersions[cName] or self.db.addonUserVersions[cleanName])
    if dbVer and dbVer ~= "" and dbVer ~= "1.4.0" then
        self.addonUserVersions = self.addonUserVersions or {}
        self.addonUserVersions[cName] = dbVer
        self.addonUserVersions[cleanName] = dbVer
        return dbVer
    end

    -- 3. If genuinely recorded in runtime cache
    if runtimeVer and runtimeVer ~= "" then
        return runtimeVer
    end
    if dbVer and dbVer ~= "" then
        return dbVer
    end

    return nil
end

function GLF:IsLegacyClient(name)
    if not name or name == "" then return false, nil end
    local cleanName = self:ShortName(name)
    local myName = self:ShortName(self:GetPlayerShortName())
    if self:IsSamePlayer(cleanName, myName) then return false, self.version end

    local cName = self.CanonicalMemberName and self:CanonicalMemberName(cleanName) or cleanName
    local ver = self:GetAddonUserVersion(cleanName) or self:GetAddonUserVersion(cName)

    if ver and ver ~= "" then
        -- Legacy if strictly less than 1.6.3
        local isOld = self:CompareVersions(ver, "1.6.3") < 0
        return isOld, ver
    end
    return false, nil
end

function GLF:ShouldDropLegacyPackets()
    if not self.db or not self.db.settings then return true end
    if self.db.settings.dropLegacyPackets == nil then
        return true
    end
    return self.db.settings.dropLegacyPackets and true or false
end

function GLF:IsAddonUser(name, sessionOnly)
    if not name or name == "" then return false end
    local cleanName = self:ShortName(name)
    local myName = self:ShortName(self:GetPlayerShortName())
    if self:IsSamePlayer(cleanName, myName) then return true end

    local cName = self.CanonicalMemberName and self:CanonicalMemberName(cleanName) or cleanName

    -- 1. Check in-memory runtime session presence (received an addon message this session)
    if self.addonUsers and (self.addonUsers[cName] or self.addonUsers[cleanName]) then
        return true
    end

    -- If caller specifically requests active session presence, do not fall back to persistent history
    if sessionOnly then
        return false
    end

    -- 2. If member is currently ONLINE in the guild roster, but has NOT sent any addon message
    -- in this session, then they ARE NOT running the addon right now!
    if self.IsPlayerOnline and (self:IsPlayerOnline(cleanName) or self:IsPlayerOnline(cName)) then
        return false
    end

    -- 3. Persistent database check (for historical offline records), strictly capped to recent activity (< 48 hours)
    if self.db and self.db.addonUsers then
        local ts = self.db.addonUsers[cName] or self.db.addonUsers[cleanName]
        if ts and type(ts) == "number" and (GetServerTime() - ts) < (86400 * 2) then
            return true
        end
    end
    return false
end

-- Native WoW Game Events (e.g., "GUILDBANKLOG_UPDATE", "TRADE_SKILL_SHOW")
function GLF:RegisterGameEvent(event, callback)
    if not gameEventCallbacks[event] then
        gameEventCallbacks[event] = {}
        pcall(function() gameEventFrame:RegisterEvent(event) end)
    end
    table.insert(gameEventCallbacks[event], callback)
end

-- ============================================================================
-- WoW: Forever Ruleset & Realm Scoping Engine
-- Gameplay Rulesets: Normal (PvE), PvP, Roleplay (RP), Roleplay PvP (RP-PvP)
-- Characters and guilds across different rulesets CANNOT interact, whisper, or invite.
-- ============================================================================
function GLF:GetRuleset(realm)
    realm = tostring(realm or GetRealmName() or "")
    local clean = string.upper(realm)
    if string.find(clean, "RP%s*PVP") or string.find(clean, "ROLEPLAY%s*PVP") then
        return "RP-PvP", "Roleplay PvP"
    elseif string.find(clean, "RP") or string.find(clean, "ROLEPLAY") then
        return "RP", "Roleplay"
    elseif string.find(clean, "PVP") then
        return "PvP", "PvP"
    else
        return "Normal", "Normal"
    end
end

function GLF:IsSameRuleset(realm1, realm2)
    local r1 = self:GetRuleset(realm1)
    local r2 = self:GetRuleset(realm2)
    return r1 == r2
end

function GLF:GetRulesetFromGuildKey(guildKey)
    if not guildKey then return "Normal" end
    local r = string.match(guildKey, "^([^-]+)%-") or guildKey
    return self:GetRuleset(r)
end

gameEventFrame:SetScript("OnEvent", function(_, event, ...)
    local callbacks = gameEventCallbacks[event]
    if callbacks then
        for i = 1, #callbacks do
            local ok, err = pcall(callbacks[i], event, ...)
            if not ok then
                GLF:Debug("GameEvent Error [" .. tostring(event) .. "]: " .. tostring(err))
            end
        end
    end
end)

-- ============================================================================
-- WoW: Forever (16001) Modern API Shims & Safe Wrappers
-- Avoids legacy global pitfalls on the 1.60.1 client
-- ============================================================================
GLF.Compat = {}

function GLF.Compat.GetItemInfo(itemIdentifier)
    if not itemIdentifier then return nil end
    if C_Item and type(C_Item.GetItemInfo) == "function" then
        return C_Item.GetItemInfo(itemIdentifier)
    elseif type(GetItemInfo) == "function" then
        return GetItemInfo(itemIdentifier)
    end
    return nil
end

-- Calculates the player's equipped average Item Level (iLvl) on WoW: Forever (16001)
-- Even though tooltips hide iLvl in Classic+, C_Item.GetDetailedItemLevelInfo & GetItemInfo(link)
-- return the internal database itemLevel! Handles 2H weapons (slot 16 counted 2x if slot 17 is empty).
local EQUIP_SLOTS_FOR_ILVL = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 }

local function GetSlotItemLevel(unit, slotId)
    local link = GetInventoryItemLink(unit, slotId)
    if not link then return 0, nil end

    local ilvl = 0
    if C_Item and C_Item.GetDetailedItemLevelInfo then
        local ok, detailed = pcall(C_Item.GetDetailedItemLevelInfo, link)
        if ok and detailed and detailed > 0 then
            ilvl = detailed
        end
    end
    if ilvl == 0 and GetDetailedItemLevelInfo then
        local ok, detailed = pcall(GetDetailedItemLevelInfo, link)
        if ok and detailed and detailed > 0 then
            ilvl = detailed
        end
    end

    local _, _, itemQuality, baseItemLevel, itemMinLevel, _, _, _, itemEquipLoc = GLF.Compat.GetItemInfo(link)
    if ilvl == 0 and baseItemLevel and baseItemLevel > 0 then
        ilvl = baseItemLevel
    end

    -- Fallback estimation from required level + rarity if custom Forever item hasn't cached baseItemLevel yet
    if ilvl == 0 and itemMinLevel and itemMinLevel > 0 then
        local qBonus = (itemQuality == 4 and 13) or (itemQuality == 3 and 7) or (itemQuality == 2 and 4) or 2
        ilvl = itemMinLevel + qBonus
    end

    return ilvl, itemEquipLoc
end

local cachedPlayerIlvl = nil
local cachedPlayerIlvlTime = 0

function GLF:GetPlayerEquippedItemLevel(forceRefresh)
    local now = GetTime()
    if not forceRefresh and cachedPlayerIlvl and (now - cachedPlayerIlvlTime) < 30 then
        return cachedPlayerIlvl
    end

    -- 1. Try native GetAverageItemLevel() if active on the 16001 Mainline engine
    if GetAverageItemLevel then
        local ok, _, avgEquipped = pcall(GetAverageItemLevel)
        if ok and avgEquipped and avgEquipped > 1 then
            cachedPlayerIlvl = math.floor(avgEquipped + 0.5)
            cachedPlayerIlvlTime = now
            return cachedPlayerIlvl
        end
    end

    -- 2. Standard 16-slot calculation (with 2H / Ranged weapon normalization)
    local totalIlvl = 0
    for _, slotId in ipairs(EQUIP_SLOTS_FOR_ILVL) do
        local slotIlvl = GetSlotItemLevel("player", slotId)
        totalIlvl = totalIlvl + (slotIlvl or 0)
    end

    local mhIlvl, mhEquipLoc = GetSlotItemLevel("player", 16)
    local ohIlvl = GetSlotItemLevel("player", 17)
    local rangedIlvl = GetSlotItemLevel("player", 18)

    if mhIlvl > 0 and ohIlvl == 0 and (mhEquipLoc == "INVTYPE_2HWEAPON" or mhEquipLoc == "INVTYPE_RANGED" or mhEquipLoc == "INVTYPE_RANGEDRIGHT") then
        -- Two-handed weapon counts for both Main-Hand and Off-Hand slots (standard 16-slot divisor)
        totalIlvl = totalIlvl + (mhIlvl * 2)
    else
        totalIlvl = totalIlvl + mhIlvl + ohIlvl
    end

    local divisor = 16
    if rangedIlvl and rangedIlvl > 0 then
        totalIlvl = totalIlvl + rangedIlvl
        divisor = 17
    end

    if totalIlvl <= 0 then
        cachedPlayerIlvl = 0
    else
        cachedPlayerIlvl = math.floor((totalIlvl / divisor) + 0.5)
    end
    cachedPlayerIlvlTime = now
    return cachedPlayerIlvl
end

-- Formats an Item Level number with color coding based on Classic / Forever gear progression
function GLF:FormatItemLevelBadge(ilvl)
    ilvl = tonumber(ilvl) or 0
    if ilvl <= 0 then
        return "|cff666666iLvl: ?|r"
    elseif ilvl >= 66 then
        return string.format("|cffA335EEiLvl %d|r", ilvl) -- Epic / Raid Tier
    elseif ilvl >= 55 then
        return string.format("|cff0070DDiLvl %d|r", ilvl) -- Pre-BiS / Endgame Rare
    elseif ilvl >= 25 then
        return string.format("|cff1EFF00iLvl %d|r", ilvl) -- Leveling Uncommon/Rare
    else
        return string.format("|cffFFFFFFiLvl %d|r", ilvl) -- Early Leveling
    end
end

function GLF.Compat.GetItemCount(itemIdentifier, includeBank)
    if not itemIdentifier then return 0 end
    if C_Item and C_Item.GetItemCount then
        return C_Item.GetItemCount(itemIdentifier, includeBank, false, false, false) or 0
    elseif GetItemCount then
        return GetItemCount(itemIdentifier, includeBank) or 0
    end
    return 0
end

function GLF.Compat.GetSpellInfo(spellIdentifier)
    if not spellIdentifier then return nil end
    if C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(spellIdentifier)
        if info then
            return info.name, nil, info.iconID, info.castTime, info.minRange, info.maxRange, info.spellID
        end
    elseif GetSpellInfo then
        return GetSpellInfo(spellIdentifier)
    end
    return nil
end

-- ============================================================================
-- Silent Addon Whisper Target Tracking & System Chat Error Suppression
-- Prevents "No player named 'xy' is currently playing" (ERR_CHAT_PLAYER_NOT_FOUND_S)
-- yellow chat spam when background sync whispers offline peers or alt characters.
-- ============================================================================
local recentAddonWhisperTargets = {}

function GLF:TrackOutgoingWhisperTarget(target)
    if not target or target == "" then return end
    local clean = string.lower(self:ShortName(target))
    local now = GetTime()
    recentAddonWhisperTargets[clean] = now
    local rawClean = string.lower(tostring(target))
    recentAddonWhisperTargets[rawClean] = now
    local firstName = string.match(clean, "^([^%s%-]+)")
    if firstName then
        recentAddonWhisperTargets[firstName] = now
    end
end

local function GLF_SystemMessageFilter(self, event, msg, ...)
    if not msg or msg == "" then return false end

    local targetName = nil
    if ERR_CHAT_PLAYER_NOT_FOUND_S then
        local pattern = string.gsub(ERR_CHAT_PLAYER_NOT_FOUND_S, "%%s", "([^']*)")
        pattern = string.gsub(pattern, "%.", "%%.")
        targetName = string.match(msg, pattern)
    end

    if not targetName then
        targetName = string.match(msg, "^No player named '([^']*)' is currently playing%.$")
            or string.match(msg, '^No player named "([^"]*)" is currently playing%.$')
            or string.match(msg, "^Nincs '([^']*)' nev[uű] j[aá]t[eé]kos j[aá]t[eé]kban%.$")
            or string.match(msg, '^Nincs "([^"]*)" nev[uű] j[aá]t[eé]kos j[aá]t[eé]kban%.$')
    end

    -- If the error was for an empty or unknown player name, silently drop it
    if targetName == "" or targetName == "Unknown" then
        return true
    end

    if targetName then
        local cleanTarget = string.lower(GLF:ShortName(targetName))
        local rawTarget = string.lower(targetName)
        local firstName = string.lower(string.match(cleanTarget, "^([^%s%-]+)") or cleanTarget)
        local now = GetTime()

        if (recentAddonWhisperTargets[cleanTarget] and (now - recentAddonWhisperTargets[cleanTarget]) < 6.0)
            or (recentAddonWhisperTargets[rawTarget] and (now - recentAddonWhisperTargets[rawTarget]) < 6.0)
            or (recentAddonWhisperTargets[firstName] and (now - recentAddonWhisperTargets[firstName]) < 6.0)
            or (GLF.IsOfficerTargetPinged and GLF:IsOfficerTargetPinged(cleanTarget)) then
            return true -- Silently suppress from chat
        end
    end

    return false
end

if ChatFrame_AddMessageEventFilter then
    ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", GLF_SystemMessageFilter)
end

function GLF.Compat.SendAddonMessage(prefix, text, chatType, target)
    if chatType == "WHISPER" then
        if not target or type(target) ~= "string" or strtrim(target) == "" or target == "Unknown" then
            return false
        end
        GLF:TrackOutgoingWhisperTarget(target)
    end
    if GLF.Modules and GLF.Modules.DevSimulator and GLF.Modules.DevSimulator.RecordPacket then
        GLF.Modules.DevSimulator:RecordPacket("OUT", chatType, target or "BROADCAST", text, prefix)
    end
    if C_ChatInfo and C_ChatInfo.SendAddonMessage then
        return C_ChatInfo.SendAddonMessage(prefix, text, chatType, target)
    elseif SendAddonMessage then
        return SendAddonMessage(prefix, text, chatType, target)
    end
    return false
end

function GLF.Compat.RegisterAddonMessagePrefix(prefix)
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        return C_ChatInfo.RegisterAddonMessagePrefix(prefix)
    elseif RegisterAddonMessagePrefix then
        return RegisterAddonMessagePrefix(prefix)
    end
    return false
end

function GLF.Compat.GuildRoster()
    if C_GuildInfo and C_GuildInfo.GuildRoster then
        C_GuildInfo.GuildRoster()
    elseif GuildRoster then
        GuildRoster()
    end
end

-- ============================================================================
-- Silent Addon-Whisper Officer Availability Pinger for Unguilded Alts
-- ============================================================================
local sessionAlreadyPinged = {}

function GLF:IsOfficerTargetPinged(targetName)
    if not targetName or targetName == "" then return false end
    local clean = string.lower(self:ShortName(targetName))
    local pingTs = sessionAlreadyPinged[clean]
    if pingTs and (GetTime() - pingTs) < 6.0 then
        return true
    end
    return false
end

function GLF:PingSingleOfficer(targetName, guildName)
    if IsInGuild() then return end
    if not targetName or targetName == "" or targetName == "Unknown" then return end

    local clean = self:ShortName(targetName)
    local lowerClean = string.lower(clean)
    local now = GetTime()
    local lastPing = sessionAlreadyPinged[lowerClean] or 0
    if (now - lastPing) < 15.0 then
        return -- Prevent infinite loop or duplicate ping within 15s
    end
    sessionAlreadyPinged[lowerClean] = now

    if not guildName or guildName == "" then
        local guildList = self.GetDetectedGuildsList and self:GetDetectedGuildsList()
        if guildList and guildList[1] then
            guildName = guildList[1].guildName
        end
    end
    if not guildName or guildName == "" then return end

    self:TrackOutgoingWhisperTarget(clean)
    local pingPayload = "INV_PING:" .. guildName
    local p2Prefix = (self.Config and self.Config.ADDON_PREFIX_V2) or "GLF2"
    self.Compat.SendAddonMessage(p2Prefix, pingPayload, "WHISPER", clean)
    if not self.Config or self.Config.DUAL_STACK_LEGACY_SEND ~= false then
        local p1Prefix = (self.Config and self.Config.ADDON_PREFIX) or "GLF16"
        self.Compat.SendAddonMessage(p1Prefix, pingPayload, "WHISPER", clean)
    end
end

function GLF:PingKnownOfficers(force)
    if IsInGuild() then return end
    local guildList = self.GetDetectedGuildsList and self:GetDetectedGuildsList()
    if not guildList or #guildList == 0 then return end

    local now = GetTime()
    if force then
        -- Clear expired pings
        for k, ts in pairs(sessionAlreadyPinged) do
            if (now - ts) > 10.0 then
                sessionAlreadyPinged[k] = nil
            end
        end
    end

    for _, gInfo in ipairs(guildList) do
        if gInfo.inviters and gInfo.guildName then
            for cShort, m in pairs(gInfo.inviters) do
                local tName = m.name or cShort
                self:PingSingleOfficer(tName, gInfo.guildName)
            end
        end
    end
end

function GLF.Compat.InviteUnit(name)
    if not name or name == "" then return end
    local target = GLF:ShortName(name)
    if GLF.GetAllGuildRosterMap then
        local rMap = GLF:GetAllGuildRosterMap()
        local rInfo = rMap[target]
        if rInfo and rInfo.name then
            target = rInfo.name
        end
    end
    if C_PartyInfo and C_PartyInfo.InviteUnit then
        pcall(C_PartyInfo.InviteUnit, target)
    elseif InviteUnit then
        pcall(InviteUnit, target)
    end
end

function GLF.Compat.GuildInvite(name)
    if not name or name == "" then return end
    local target = GLF:ShortName(name)
    if GLF.GetAllGuildRosterMap then
        local rMap = GLF:GetAllGuildRosterMap()
        local rInfo = rMap[target]
        if rInfo and rInfo.name then
            target = rInfo.name
        end
    end
    if C_GuildInfo and C_GuildInfo.Invite then
        pcall(C_GuildInfo.Invite, target)
    elseif GuildInvite then
        pcall(GuildInvite, target)
    end
end

-- Robust player name comparison for WoW: Forever (handles "Hachi" vs "Hachi Dog" & case differences,
-- while respecting AmbiguousFirstNames in 1000-member guilds so two players sharing a first name never collide!)
function GLF:IsSamePlayer(nameA, nameB)
    if not nameA or not nameB or nameA == "" or nameB == "" then return false end
    if nameA == nameB then return true end
    local a = string.lower(self:ShortName(nameA))
    local b = string.lower(self:ShortName(nameB))
    if a == b then return true end

    local firstA = string.match(a, "^([^%s%-]+)")
    local firstB = string.match(b, "^([^%s%-]+)")
    if firstA and firstB and firstA == firstB then
        if self.AmbiguousFirstNames and self.AmbiguousFirstNames[firstA] then
            return false
        end
        if a == firstA or b == firstB then
            return true
        end
    end
    return false
end

-- ============================================================================
-- Utility Helpers (Hashing, Formatting, Player Context)
-- ============================================================================

function GLF:Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffE5B842[Guild Ledger: Forever]|r " .. tostring(msg))
end

function GLF:Debug(msg)
    if self.db and self.db.settings and self.db.settings.debugMode then
        DEFAULT_CHAT_FRAME:AddMessage("|cff888888[GLF Debug]|r " .. tostring(msg))
    end
end

-- Deterministic DJB2 / FNV-1a style 32-bit hex hash for transaction deduplication & sync state
function GLF:HashString(str)
    str = tostring(str or "")
    local hash = 2166136261
    for i = 1, #str do
        hash = bit.bxor(hash, string.byte(str, i))
        hash = (hash * 16777619) % 4294967296
    end
    return string.format("%08x", hash)
end

-- Strip ONLY the trailing "-RealmName" suffix while preserving WoW: Forever First + Surname!
-- In WoW: Forever (16001), character names have a First Name and Surname (e.g. "Hachi Dog" or "Astor Longeved",
-- which CHAT_MSG_ADDON / GuildRoster may format as "Hachi-Dog-Forever" or "Hachi Dog-Forever").
local cachedRealmSuffixes = nil

local function GetRealmSuffixesToStrip()
    if cachedRealmSuffixes then return cachedRealmSuffixes end
    local list = {}
    local r1 = GetNormalizedRealmName and GetNormalizedRealmName()
    local r2 = GetRealmName and GetRealmName()
    if r1 and r1 ~= "" then
        table.insert(list, "-" .. r1)
        table.insert(list, "-" .. string.gsub(r1, "%s+", ""))
    end
    if r2 and r2 ~= "" then
        table.insert(list, "-" .. r2)
        table.insert(list, "-" .. string.gsub(r2, "%s+", ""))
    end
    if #list > 0 then
        cachedRealmSuffixes = list
    end
    return list
end

function GLF:ShortName(fullName)
    if not fullName or fullName == "" then return "Unknown" end
    local clean = tostring(fullName)

    -- 1. Strip known realm suffix from the end (e.g. "-Forever" or "-WoWForever")
    local suffixes = GetRealmSuffixesToStrip()
    for _, suf in ipairs(suffixes) do
        if #clean > #suf and string.lower(string.sub(clean, -#suf)) == string.lower(suf) then
            clean = string.sub(clean, 1, #clean - #suf)
            break
        end
    end

    -- 2. If there is still a trailing "-Realm" after a space (e.g. "Hachi Dog-Realm"), strip after the last hyphen
    if string.find(clean, "%s") and string.find(clean, "%-") then
        clean = string.gsub(clean, "%-[^%-%s]+$", "")
    elseif select(2, string.gsub(clean, "%-", "")) >= 2 then
        -- Format like "First-Last-Realm" -> strip only the last "-Realm" segment
        clean = string.gsub(clean, "%-[^%-]+$", "")
    end

    -- 3. Resolve against Guild Roster if only first name was passed (e.g. "Hachi" -> "Hachi Dog")
    -- Never alias if multiple members share this first name (ambiguous first name collision!)
    local lowClean = string.lower(clean)
    if self.AmbiguousFirstNames and self.AmbiguousFirstNames[lowClean] then
        return clean
    end
    if self.RosterShortToFull and self.RosterShortToFull[lowClean] then
        return self.RosterShortToFull[lowClean]
    end

    return clean
end

-- Resolves full character name (First + Surname) from a WoW unit token ("player", "party1", "target", etc.)
-- On WoW: Forever (1.60.1 / Camelot engine), UnitName(unit) returns (firstName, surname)
function GLF:GetUnitFullName(unit)
    if not unit or not UnitExists(unit) then return nil end
    local name, surname = UnitName(unit)
    if not name or name == "" or name == "Unknown" then return nil end
    if surname and type(surname) == "string" and surname ~= "" and surname ~= name then
        if not string.find(name, " ", 1, true) then
            return name .. " " .. surname
        end
        return name
    end

    if UnitFullName then
        local fn, sn = UnitFullName(unit)
        if fn and sn and type(sn) == "string" and sn ~= "" and sn ~= fn then
            if not string.find(fn, " ", 1, true) then
                return fn .. " " .. sn
            end
            return fn
        elseif fn and fn ~= "" then
            return fn
        end
    end

    if not string.find(name, " ", 1, true) then
        local _, uClass = UnitClass(unit)
        local uLevel = UnitLevel(unit)
        local effectiveLevel = (uLevel and uLevel > 1) and uLevel or nil
        return self:CanonicalMemberName(name, uClass, effectiveLevel)
    end

    return name
end

-- Resolves the full canonical member name (First + Last Name) from Guild Roster or active units
function GLF:CanonicalMemberName(name, classHint, levelHint)
    if not name or name == "" then return "Unknown" end
    local clean = self:ShortName(name)
    if string.find(clean, " ", 1, true) then
        return clean
    end

    local lowClean = string.lower(clean)

    -- 1. Check self.RosterShortToFull cache (populated by GetAllGuildRosterMap)
    if not (self.AmbiguousFirstNames and self.AmbiguousFirstNames[lowClean]) then
        if self.RosterShortToFull and self.RosterShortToFull[lowClean] then
            return self.RosterShortToFull[lowClean]
        end
    end

    -- 2. Ensure guild roster cache is warm
    local rMap = self.GetAllGuildRosterMap and self:GetAllGuildRosterMap()
    if not (self.AmbiguousFirstNames and self.AmbiguousFirstNames[lowClean]) then
        if self.RosterShortToFull and self.RosterShortToFull[lowClean] then
            return self.RosterShortToFull[lowClean]
        end
    end

    -- 3. Check FindGuildMemberInfo
    if self.FindGuildMemberInfo then
        local info = self:FindGuildMemberInfo(clean) or self:FindGuildMemberInfo(lowClean)
        if info and info.name and string.find(info.name, " ", 1, true) then
            return info.name
        end
    end

    -- 4. Dynamic prefix scan over guild roster (matches "clean <Surname>")
    if rMap then
        local candidates = {}
        for fullName, mObj in pairs(rMap) do
            if fullName and string.find(fullName, " ", 1, true) then
                local first = string.match(fullName, "^([^%s%-]+)")
                if first and string.lower(first) == lowClean then
                    table.insert(candidates, mObj)
                end
            end
        end

        if #candidates == 1 then
            local res = candidates[1].name or candidates[1].rawRosterName
            if res and res ~= "" then return res end
        elseif #candidates > 1 then
            -- Sort candidates deterministically before evaluating to ensure stable selection:
            -- 1. Online first
            -- 2. Highest level first (Level 60 Main always beats level 3 alt!)
            -- 3. Alphabetical by name
            table.sort(candidates, function(a, b)
                local onA = a.online and 1 or 0
                local onB = b.online and 1 or 0
                if onA ~= onB then return onA > onB end
                local lvA = a.level or 0
                local lvB = b.level or 0
                if lvA ~= lvB then return lvA > lvB end
                return (a.name or "") < (b.name or "")
            end)

            local effectiveLevelHint = (levelHint and levelHint > 1) and levelHint or nil

            local best = nil
            local bestScore = -1
            for _, cand in ipairs(candidates) do
                local score = 0
                if classHint and cand.class and string.upper(cand.class) == string.upper(classHint) then
                    score = score + 10
                end
                if effectiveLevelHint and cand.level then
                    local diff = math.abs(cand.level - effectiveLevelHint)
                    if diff == 0 then score = score + 5
                    elseif diff <= 3 then score = score + 2 end
                end
                if cand.online then
                    score = score + 2
                end
                -- Level weight: higher level characters get small tie-break preference
                score = score + math.min(1.0, (cand.level or 0) / 100)

                if score > bestScore then
                    bestScore = score
                    best = cand
                end
            end
            if best and best.name then
                return best.name
            end
            if candidates[1] and candidates[1].name then
                return candidates[1].name
            end
        end
    end

    -- 5. Fallback: check live party/raid units or target/mouseover
    if IsInGroup and IsInGroup() then
        local num = (IsInRaid and IsInRaid()) and 40 or 4
        local prefix = (IsInRaid and IsInRaid()) and "raid" or "party"
        for i = 1, num do
            local u = prefix .. i
            if UnitExists(u) then
                local uFull = self:GetUnitFullName(u)
                if uFull and string.find(uFull, " ", 1, true) then
                    local first = string.match(uFull, "^([^%s%-]+)")
                    if first and string.lower(first) == lowClean then
                        return uFull
                    end
                end
            end
        end
    end

    -- 6. Fallback: check known active addon users database
    if self.db and self.db.addonUsers then
        for uName in pairs(self.db.addonUsers) do
            if uName and string.find(uName, " ", 1, true) then
                local first = string.match(uName, "^([^%s%-]+)")
                if first and string.lower(first) == lowClean then
                    return uName
                end
            end
        end
    end

    return clean
end

-- ============================================================================
-- Unified Intelligent Entity Resolution Engine for Guild Characters
-- Fuses: AltTracker DB + Guild Rank (HU/EN) + Notes (HU/EN) + Forever Full Name Index
-- Guarantees: Zero False-Positives, Zero Ghost Characters, 100% Full Canonical Names!
-- ============================================================================
local NOTE_STOPWORDS = {
    -- Professions (HU & EN)
    ["alchemy"] = true, ["alch"] = true, ["alkimia"] = true,
    ["herbalism"] = true, ["herb"] = true, ["herba"] = true, ["gyogynoveny"] = true,
    ["mining"] = true, ["miner"] = true, ["banyaszat"] = true,
    ["blacksmithing"] = true, ["blacksmith"] = true, ["bs"] = true, ["kovacs"] = true,
    ["engineering"] = true, ["engi"] = true, ["mernok"] = true,
    ["tailoring"] = true, ["tailor"] = true, ["szabo"] = true,
    ["enchanting"] = true, ["enchant"] = true, ["ench"] = true, ["encsi"] = true, ["bujolo"] = true,
    ["leatherworking"] = true, ["leather"] = true, ["lw"] = true, ["borfeldolgozo"] = true,
    ["skinning"] = true, ["skin"] = true, ["nyuzas"] = true,
    ["cooking"] = true, ["cook"] = true, ["fozes"] = true,
    ["firstaid"] = true, ["fa"] = true, ["elsosegely"] = true,
    ["fishing"] = true, ["horgaszat"] = true,
    -- Roles / Specs
    ["tank"] = true, ["healer"] = true, ["heal"] = true, ["dps"] = true,
    ["holy"] = true, ["prot"] = true, ["protection"] = true, ["fury"] = true, ["arms"] = true,
    ["shadow"] = true, ["disc"] = true, ["discipline"] = true, ["resto"] = true, ["restoration"] = true,
    ["feral"] = true, ["balance"] = true, ["boomkin"] = true,
    ["frost"] = true, ["fire"] = true, ["arcane"] = true,
    ["destro"] = true, ["affli"] = true, ["affliction"] = true, ["demo"] = true,
    ["combat"] = true, ["sub"] = true, ["subtlety"] = true, ["assassination"] = true,
    -- Status / Time
    ["afk"] = true, ["break"] = true, ["hiatus"] = true, ["inactive"] = true,
    ["trial"] = true, ["casual"] = true, ["friend"] = true, ["irl"] = true,
    ["twink"] = true, ["bank"] = true, ["vault"] = true, ["mule"] = true,
    ["raid"] = true, ["bench"] = true, ["pvp"] = true, ["pve"] = true, ["dnd"] = true,
    ["mon"] = true, ["tue"] = true, ["wed"] = true, ["thu"] = true, ["fri"] = true, ["sat"] = true, ["sun"] = true,
    ["jan"] = true, ["feb"] = true, ["mar"] = true, ["apr"] = true, ["may"] = true, ["jun"] = true,
    ["jul"] = true, ["aug"] = true, ["sep"] = true, ["oct"] = true, ["nov"] = true, ["dec"] = true,
}

local ALT_RANK_KEYWORDS = {
    "alt", "alts", "twink", "twinks", "bank", "vault", "mule", "storage",
    "secondary", "altok", "masod", "masodkarakter", "bankos", "raktar"
}

function GLF:ResolveGuildCharacterIdentity(memberName, rankName, rankIndex, publicNote, officerNote)
    if not memberName or memberName == "" then return nil end
    local cleanMember = self:CanonicalMemberName(memberName)
    local lowMember = string.lower(cleanMember)
    local memberFirst = string.match(lowMember, "^([^%s%-]+)") or lowMember
    local memberLast = string.match(lowMember, "%s+([^%s%-]+)$")

    -- 1. Check AltTracker database (explicit officer/player links - Highest Priority)
    local dbMain = self.GetMainForCharacter and self:GetMainForCharacter(cleanMember, false)
    if dbMain and not self:IsSamePlayer(dbMain, cleanMember) then
        local canonMain = self:CanonicalMemberName(dbMain)
        if canonMain and canonMain ~= "" then
            return {
                isAlt = true,
                mainName = canonMain,
                source = "ALTTRACKER",
            }
        end
    end

    -- 2. Check if Rank explicitly indicates an Alt
    local isAltRank = false
    if rankName and rankName ~= "" then
        local lowRank = string.lower(rankName)
        for _, kw in ipairs(ALT_RANK_KEYWORDS) do
            if string.find(lowRank, kw, 1, true) then
                isAltRank = true
                break
            end
        end
    end

    -- 3. Note parsing (Public and Officer Notes)
    local combinedNotes = { publicNote or "", officerNote or "" }
    local candidateName = nil

    local function TestCandidate(rawCand)
        if not rawCand or rawCand == "" then return nil end
        -- Clean punctuation and trailing/leading separators
        local cand = string.gsub(rawCand, "^[%s%-%:%(%)\\%/%.]+", "")
        cand = string.gsub(cand, "[%s%-%:%(%)\\%/%.]+$", "")
        cand = strtrim(cand)
        if string.len(cand) < 2 then return nil end

        local lowCand = string.lower(cand)
        -- Check Stopwords blacklist
        local firstToken = string.match(lowCand, "^([^%s%-]+)") or lowCand
        if NOTE_STOPWORDS[lowCand] or NOTE_STOPWORDS[firstToken] then
            return nil
        end

        -- Check Self-Reference (Anti-Ghost: Hachi Dog vs Hachi)
        if self:IsSamePlayer(cand, cleanMember) or lowCand == memberFirst or (memberLast and lowCand == memberLast) then
            return nil
        end

        -- Entity Resolution against actual Guild Roster
        -- A) Exact or Canonical Member lookup
        local rInfo = self:FindGuildMemberInfo(cand)
        if rInfo and rInfo.name and not self:IsSamePlayer(rInfo.name, cleanMember) then
            return rInfo.name
        end

        -- B) Check self.RosterShortToFull (First name mapping)
        if self.RosterShortToFull and self.RosterShortToFull[lowCand] then
            local fullName = self.RosterShortToFull[lowCand]
            if fullName and not self:IsSamePlayer(fullName, cleanMember) then
                return fullName
            end
        end

        -- C) Family / Surname matching: if alt has surname and cand matches family
        if memberLast then
            local familyName = firstToken .. " " .. memberLast
            local fInfo = self:FindGuildMemberInfo(familyName)
            if fInfo and fInfo.name and not self:IsSamePlayer(fInfo.name, cleanMember) then
                return fInfo.name
            end
        end

        -- D) Prefix match in roster for truncated notes (e.g. "Grifas Rom" -> "Grifas Roman")
        local rMap = self:GetAllGuildRosterMap()
        if rMap then
            for rName, mObj in pairs(rMap) do
                if rName and string.find(rName, " ", 1, true) and not self:IsSamePlayer(rName, cleanMember) then
                    local lowR = string.lower(rName)
                    if string.sub(lowR, 1, string.len(lowCand)) == lowCand then
                        return mObj.name or rName
                    end
                end
            end
        end

        return nil
    end

    -- Match patterns in notes
    for _, rawNote in ipairs(combinedNotes) do
        if rawNote and rawNote ~= "" then
            -- Pattern: Alt - Main: <Name> or Alt.Main : <Name>
            local c = string.match(rawNote, "[Aa][Ll][Tt][%s.:%-]+[Mm][Aa][Ii][Nn][%s.:%-]+([%a%s]+)")
            candidateName = candidateName or TestCandidate(c)

            -- Pattern: Alt - <Name> or Alt: <Name> or Alt. <Name>
            if not candidateName then
                c = string.match(rawNote, "[Aa][Ll][Tt][%s.:%-]+([%a%s]+)")
                candidateName = candidateName or TestCandidate(c)
            end

            -- Pattern: ALT (<Name>...)
            if not candidateName then
                c = string.match(rawNote, "[Aa][Ll][Tt][%s.:%-]*%(([%a%s]+)")
                candidateName = candidateName or TestCandidate(c)
            end

            -- Pattern: <Name> alt or <Name>'s alt or <Name> altja
            if not candidateName then
                c = string.match(rawNote, "([%a%s]+)%s+[Aa][Ll][Tt]")
                    or string.match(rawNote, "([%a%s]+)'s%s+[Aa][Ll][Tt]")
                    or string.match(rawNote, "([%a%s]+)%s+[Aa][Ll][Tt][Jj][Aa]")
                    or string.match(rawNote, "([%a%s]+)%s+[Mm][Aaá][Ss][Oo][Dd]")
                candidateName = candidateName or TestCandidate(c)
            end

            -- Pattern: Alt of <Name>
            if not candidateName then
                c = string.match(rawNote, "[Aa][Ll][Tt]%s+[Oo][Ff]%s+([%a%s]+)")
                candidateName = candidateName or TestCandidate(c)
            end

            -- Pattern: Main: <Name> or Main - <Name> or Main is <Name>
            if not candidateName then
                c = string.match(rawNote, "[Mm][Aa][Ii][Nn][%s.:%-]+([%a%s]+)")
                    or string.match(rawNote, "[Mm][Aa][Ii][Nn]%s+[Ii][Ss]%s+([%a%s]+)")
                candidateName = candidateName or TestCandidate(c)
            end

            -- Pattern: Lone parenthesis (Name) or [Name]
            if not candidateName then
                c = string.match(rawNote, "^%s*%(([%a%s]+)%)%s*$")
                    or string.match(rawNote, "^%s*%[([%a%s]+)%]%s*$")
                candidateName = candidateName or TestCandidate(c)
            end

            if candidateName then break end
        end
    end

    if candidateName then
        return {
            isAlt = true,
            mainName = candidateName,
            source = "NOTE",
        }
    end

    if isAltRank then
        return {
            isAlt = true,
            mainName = nil, -- Unlinked Alt
            source = "RANK",
        }
    end

    return {
        isAlt = false,
        mainName = cleanMember,
        source = "MAIN",
    }
end

-- ============================================================================
-- Developer Diagnostic Utility: Dumps full Guild Roster snapshot to SavedVariables
-- ============================================================================
function GLF:DumpRosterSnapshot()
    if not IsInGuild() then
        self:Print("|cffF56565[Dev Roster Dump]|r Nincs klanod, vagy nem vagy klanban!")
        return
    end

    local num = GetNumGuildMembers()
    if not num or num == 0 then
        self:Print("|cffF56565[Dev Roster Dump]|r A klannevsor ures vagy meg nem toltodott be. Nyisd meg a Klan ablakot egyszer!")
        return
    end

    self.db = self.db or {}
    self.db.devRosterDump = {
        timestamp = time(),
        savedAt = date("!%Y-%m-%d %H:%M:%S UTC"),
        guildName = GetGuildInfo("player") or "Unknown Guild",
        totalMembers = num,
        members = {},
    }

    local dump = self.db.devRosterDump
    local trueMainsCount = 0
    local linkedAltsCount = 0
    local unlinkedAltsCount = 0

    for i = 1, num do
        local name, rankName, rankIndex, level, _, zone, publicNote, officerNote, online, _, classFileName = GetGuildRosterInfo(i)
        if name then
            local yOff, mOff, dOff = 0, 0, 0
            if not online then
                yOff, mOff, dOff = GetGuildRosterLastOnline(i)
            end
            local daysOffline = (yOff or 0) * 365 + (mOff or 0) * 30 + (dOff or 0)

            local identity = self.ResolveGuildCharacterIdentity and self:ResolveGuildCharacterIdentity(name, rankName, rankIndex, publicNote, officerNote)
            local resType = "UNKNOWN"
            local resMain = nil

            if identity then
                if not identity.isAlt then
                    resType = "MAIN"
                    trueMainsCount = trueMainsCount + 1
                elseif identity.mainName then
                    resType = "ALT_LINKED"
                    resMain = identity.mainName
                    linkedAltsCount = linkedAltsCount + 1
                else
                    resType = "ALT_UNLINKED"
                    unlinkedAltsCount = unlinkedAltsCount + 1
                end
            end

            table.insert(dump.members, {
                index = i,
                name = name,
                fullName = (self.CanonicalMemberName and self:CanonicalMemberName(name)) or name,
                rankName = rankName or "",
                rankIndex = rankIndex or 99,
                level = level or 1,
                class = classFileName or "WARRIOR",
                zone = zone or "",
                publicNote = publicNote or "",
                officerNote = officerNote or "",
                online = online and true or false,
                daysOffline = daysOffline,
                resType = resType,
                resMain = resMain,
            })
        end
    end

    self:Print(string.format(
        "|cff00FFB0[Dev Roster Dump SIKER]|r %d tag mentve a SavedVariables-be!\n" ..
        "  |cffE5B842Fokarakterek (Mains):|r %d  |  |cff38D975Kapcsolt Altok:|r %d  |  |cffA0AEC0Kapcsolatlan Altok:|r %d\n" ..
        "  |cff66CCFFIrj be egy '/reload'-ot, hogy kiirja a WTF lemezfajlba!|r",
        #dump.members, trueMainsCount, linkedAltsCount, unlinkedAltsCount
    ))
end

-- Resolves and caches the exact player name (First + Surname) so it never loops over the Guild Roster repeatedly
local cachedPlayerFullName = nil

function GLF:GetPlayerShortName()
    if cachedPlayerFullName then
        return cachedPlayerFullName
    end
    local rawFullName = self:GetUnitFullName("player")
    if rawFullName and string.find(rawFullName, " ", 1, true) then
        cachedPlayerFullName = rawFullName
        return cachedPlayerFullName
    end
    local rawUnitName = UnitName("player")
    if IsInGuild() and GetNumGuildMembers then
        local numTotal = GetNumGuildMembers() or 0
        for i = 1, numTotal do
            local rName = GetGuildRosterInfo(i)
            if rName then
                local cleanRName = self:ShortName(rName)
                if cleanRName == rawUnitName or string.match(cleanRName, "^([^%s%-]+)") == rawUnitName then
                    cachedPlayerFullName = cleanRName
                    return cleanRName
                end
            end
        end
    end
    return rawFullName or rawUnitName or "Player"
end

function GLF:GetGuildName()
    if not IsInGuild() then return nil end
    local guildName = GetGuildInfo("player")
    if guildName and guildName ~= "" then
        return guildName
    end
    if self.currentGuildKey then
        local extracted = string.match(self.currentGuildKey, "%-(.+)$")
        if extracted and extracted ~= "LocalGuild" and extracted ~= "Pending-LocalGuild" and extracted ~= "Solo-LocalGuild" then
            return extracted
        end
    end
    return nil
end

function GLF:GetCleanRealmName()
    local realm = (GetNormalizedRealmName and GetNormalizedRealmName())
    if not realm or realm == "" then
        realm = (GetRealmName and GetRealmName())
    end
    if not realm or realm == "" then
        -- Check if we already recorded a realm for this player or account
        local myShort = self:GetPlayerShortName()
        if self.db and self.db.accountCharacters and self.db.accountCharacters[myShort] then
            realm = self.db.accountCharacters[myShort].realm
        end
    end
    if not realm or realm == "" then
        -- Scan existing guild keys in SavedVariables to find matching realm
        if self.db and self.db.guilds then
            local gName = GetGuildInfo("player")
            if gName and gName ~= "" then
                for k in pairs(self.db.guilds) do
                    local r, g = string.match(k, "^([^-]+)%-(.+)$")
                    if g == gName and r and r ~= "" and r ~= "Solo" and r ~= "Pending" then
                        realm = r
                        break
                    end
                end
            end
        end
    end
    if not realm or realm == "" then
        realm = "CAMWOWEU5Realm1PvE" -- Mainline Forever server fallback
    end
    realm = string.gsub(realm, "%s+", "")
    return realm
end

function GLF:GetGuildKey()
    if not IsInGuild() then
        return "Solo-LocalGuild"
    end
    local guildName = GetGuildInfo("player")
    if not guildName or guildName == "" then
        return "Pending-LocalGuild"
    end
    local realm = self:GetCleanRealmName()
    return realm .. "-" .. guildName
end

-- Format number with comma thousands separator (e.g. 10,000)
function GLF:FormatNumber(n)
    n = tonumber(n) or 0
    local formatted = tostring(math.floor(n))
    local k
    while true do
        formatted, k = string.gsub(formatted, "^(-?%d+)(%d%d%d)", "%1,%2")
        if k == 0 then break end
    end
    return formatted
end

-- Format copper into colored Gold / Silver / Copper string
function GLF:FormatMoney(copper, shortGoldOnly)
    copper = tonumber(copper) or 0
    local isNegative = copper < 0
    copper = math.abs(math.floor(copper))

    local gold = math.floor(copper / 10000)
    local silver = math.floor((copper % 10000) / 100)
    local cop = copper % 100

    local sign = isNegative and "-" or ""
    if shortGoldOnly and gold >= 10 then
        return string.format("%s|cffFFD700%dg|r", sign, gold)
    end

    local parts = {}
    if gold > 0 then
        table.insert(parts, string.format("|cffFFD700%dg|r", gold))
    end
    if silver > 0 or (gold > 0 and cop > 0) then
        table.insert(parts, string.format("|cffC7C7CF%ds|r", silver))
    end
    if cop > 0 or #parts == 0 then
        table.insert(parts, string.format("|cffEDA55F%dc|r", cop))
    end
    return sign .. table.concat(parts, " ")
end

function GLF:FormatTime(seconds)
    seconds = math.max(0, math.floor((seconds or 0) + 0.5))
    local m = math.floor(seconds / 60)
    local s = seconds % 60
    return string.format("%d:%02d", m, s)
end

function GLF:FormatRelativeTime(timestamp)
    local isHu = (GLF.GetLocale and GLF:GetLocale() == "huHU")
    if not timestamp or timestamp <= 0 then
        return isHu and "Soha" or "Never"
    end
    local diff = math.max(0, GetServerTime() - timestamp)
    if diff < 60 then
        return isHu and "épp most" or (diff .. "s ago")
    elseif diff < 3600 then
        local m = math.floor(diff / 60)
        return isHu and (m .. " perce") or (m .. "m ago")
    elseif diff < 86400 then
        local h = math.floor(diff / 3600)
        return isHu and (h .. " órája") or (h .. "h ago")
    else
        local d = math.floor(diff / 86400)
        return isHu and (d .. " napja") or (d .. "d ago")
    end
end

-- ============================================================================
-- Addon Bootstrap Lifecycle
-- ============================================================================
GLF:RegisterGameEvent("ADDON_LOADED", function(_, addonName)
    if addonName ~= ADDON_NAME then return end

    if GLF.InitDatabase then
        GLF:InitDatabase()
    end

    if GLF.SyncEngine and GLF.SyncEngine.Init then
        GLF.SyncEngine:Init()
    end

    for name, mod in pairs(GLF.Modules) do
        if type(mod.Init) == "function" then
            local ok, err = pcall(mod.Init, mod)
            if not ok then
                GLF:Print("Module Init Error [" .. name .. "]: " .. tostring(err))
            end
        end
    end

    if GLF.UI and GLF.UI.Init then
        GLF.UI:Init()
    end

    -- Cold boot / fresh startup UI localization update after all frames and modules are initialized
    if GLF.UI and GLF.UI.UpdateAllLocalizedTexts then
        GLF.UI:UpdateAllLocalizedTexts()
    end

    GLF:Print(string.format("|cff38D975v%s|r loaded (Interface %d). Type |cff66CCFF/glf|r or |cff66CCFF/guildledger|r to open.", GLF.version, GLF.interfaceVersion))
end)

GLF:RegisterGameEvent("PLAYER_LOGIN", function()
    -- Re-apply saved locale strictly on PLAYER_LOGIN to ensure SavedVariables are active and all UI labels refreshed
    if GLF.db then
        GLF.db.global = GLF.db.global or {}
        if not GLF.db.global.language then
            local isHunAddon = (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("World of HunCraft"))
                or (IsAddOnLoaded and IsAddOnLoaded("World of HunCraft"))
            local clientLocale = (GetLocale and GetLocale()) or "enUS"
            if isHunAddon or clientLocale == "huHU" then
                GLF.db.global.language = "huHU"
            else
                GLF.db.global.language = "enUS"
            end
        end
        if GLF.SetLocale then
            GLF:SetLocale(GLF.db.global.language)
        end
    end
    if GLF.UI and GLF.UI.UpdateAllLocalizedTexts then
        GLF.UI:UpdateAllLocalizedTexts()
    end
end)

GLF:RegisterGameEvent("PLAYER_ENTERING_WORLD", function()
    -- Defer roster query until Blizzard UI finishes initial secure setup
    C_Timer.After(2.5, function()
        GLF.Compat.GuildRoster()
        if GLF.RebuildRankPermissionCache then
            GLF:RebuildRankPermissionCache()
        end
        if GLF.Database and GLF.Database.UpdateCurrentAccountCharacter then
            GLF.Database:UpdateCurrentAccountCharacter()
        end
        if not IsInGuild() then
            if GLF.PingKnownOfficers then
                GLF:PingKnownOfficers(true)
            end
            if GLF.UI and GLF.UI.ShowUnguildedAltToast then
                GLF.UI:ShowUnguildedAltToast()
            end
        end
    end)
    C_Timer.After(5.0, function()
        if GLF.Database then
            if GLF.Database.UpdateCurrentAccountCharacter then
                GLF.Database:UpdateCurrentAccountCharacter()
            end
            GLF.Database:RefreshGuildContext()
            if GLF.Database.PruneLargeGuildData then
                GLF.Database:PruneLargeGuildData()
            end
        end
        if GLF.SyncEngine then
            GLF.SyncEngine:BroadcastStateSummary("ENTER_WORLD")
        end
        if GLF.RebuildChatBadgeCache then
            GLF:RebuildChatBadgeCache()
        end
    end)
end)

-- Invalidate online presence cache when players log in / out / zone (instant on login, snappy debounce after)
local rosterTimer = nil
local isFirstRosterAfterLogin = true
local function OnGuildRosterChanged()
    if isFirstRosterAfterLogin then
        isFirstRosterAfterLogin = false
        if GLF.InvalidateRosterCaches then
            GLF:InvalidateRosterCaches()
        end
        return
    end
    if rosterTimer then return end
    rosterTimer = C_Timer.NewTimer(1.5, function()
        rosterTimer = nil
        if GLF.InvalidateRosterCaches then
            GLF:InvalidateRosterCaches()
        end
        if GLF.Database and GLF.Database.PruneStaleInspectedGear then
            GLF.Database:PruneStaleInspectedGear()
        end

        -- Dismiss officer invite tickets if applicant already joined the guild
        if GLF.pendingInviteTickets and next(GLF.pendingInviteTickets) then
            local rMap = (GLF.GetAllGuildRosterMap and GLF:GetAllGuildRosterMap()) or {}
            for altName in pairs(GLF.pendingInviteTickets) do
                if rMap[altName] and GLF.UI and GLF.UI.DismissOfficerInviteTicket then
                    GLF.UI:DismissOfficerInviteTicket(altName)
                end
            end
        end
        local offFrame = GLF.UI and GLF.UI.officerInviteTicketFrame
        if offFrame and offFrame:IsShown() and offFrame.currentAltName then
            local rMap = (GLF.GetAllGuildRosterMap and GLF:GetAllGuildRosterMap()) or {}
            if rMap[offFrame.currentAltName] and GLF.UI and GLF.UI.DismissOfficerInviteTicket then
                GLF.UI:DismissOfficerInviteTicket(offFrame.currentAltName)
            end
        end
    end)
end
GLF:RegisterGameEvent("GUILD_ROSTER_UPDATE", OnGuildRosterChanged)

-- Safe delayed post-login check for stale inspected gear and memory reclamation (runs ONCE on initial login)
local hasDoneStartupGC = false
GLF:RegisterGameEvent("PLAYER_ENTERING_WORLD", function()
    if not hasDoneStartupGC then
        hasDoneStartupGC = true
        if C_Timer and C_Timer.After then
            C_Timer.After(8.0, function()
                if GLF.Database and GLF.Database.PruneStaleInspectedGear then
                    GLF.Database:PruneStaleInspectedGear()
                end
            end)
            -- Collect compilation and startup garbage ONCE after initial login (never on dungeon/portal zoning)
            C_Timer.After(12.0, function()
                if collectgarbage then
                    collectgarbage("collect")
                end
            end)
        end
    end
end)

-- Rebuild chat badges ONLY when guild ranks or badges actually change!
local rankChangeTimer = nil
local function OnGuildRanksChanged()
    if GLF.RebuildRankPermissionCache then
        GLF:RebuildRankPermissionCache()
    end
    if GLF.Database and GLF.Database.UpdateCurrentAccountCharacter then
        GLF.Database:UpdateCurrentAccountCharacter()
    end
    if rankChangeTimer then return end
    rankChangeTimer = C_Timer.NewTimer(2.0, function()
        rankChangeTimer = nil
        if GLF.RebuildRankPermissionCache then
            GLF:RebuildRankPermissionCache()
        end
        if GLF.Database and GLF.Database.UpdateCurrentAccountCharacter then
            GLF.Database:UpdateCurrentAccountCharacter()
        end
        if GLF.RebuildChatBadgeCache then
            GLF:RebuildChatBadgeCache()
        end
    end)
end
GLF:RegisterGameEvent("PLAYER_GUILD_UPDATE", OnGuildRanksChanged)
GLF:RegisterGameEvent("GUILD_RANKS_UPDATE", OnGuildRanksChanged)

-- ============================================================================
-- Silent Mouseover & Target Equipment Crawler (Module 2.B)
-- Scans equipped items of guild members quietly when out of combat
-- Integrates with TacoTip and GearScore if available
-- ============================================================================
local lastInspectedUnit = nil
local lastInspectTime = {}

local function TryCrawlUnit(unit)
    if not unit or not UnitExists(unit) then return end
    if not UnitIsPlayer(unit) then return end
    if (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player")) then return end
    if InspectFrame and InspectFrame:IsShown() then return end

    local name = GLF:GetUnitFullName(unit)
    if not name or name == "" or name == "Unknown" then return end
    local cleanName = GLF:ShortName(name)
    local myName = GLF:GetPlayerShortName()

    -- Only crawl guild members (or self)
    if not GLF:IsSamePlayer(cleanName, myName) then
        if not (UnitIsInMyGuild and UnitIsInMyGuild(unit)) then
            local rMap = GLF.GetAllGuildRosterMap and GLF:GetAllGuildRosterMap() or {}
            if not rMap[cleanName] and not rMap[GLF:CanonicalMemberName(cleanName)] then return end
        end
    end

    -- Throttle: do not inspect the same player more than once every 60s
    local now = GetTime()
    if lastInspectTime[cleanName] and (now - lastInspectTime[cleanName]) < 60 then
        return
    end

    if GLF:IsSamePlayer(cleanName, myName) then
        -- Self inspection: read directly
        lastInspectTime[cleanName] = now
        pcall(function()
            local gear = {}
            for slotId = 1, 19 do
                local link = GetInventoryItemLink("player", slotId)
                if link then gear[slotId] = link end
            end
            if GLF.db then
                GLF.db.factionrealm = GLF.db.factionrealm or {}
                GLF.db.factionrealm.inspectedGear = GLF.db.factionrealm.inspectedGear or {}
                GLF.db.inspectedGear = GLF.db.factionrealm.inspectedGear
                local _, cls = UnitClass("player")
                GLF.db.factionrealm.inspectedGear[cleanName] = {
                    slots = gear,
                    updatedAt = GetServerTime(),
                    class = cls,
                    level = UnitLevel("player"),
                }
            end
        end)
        return
    end

    -- External unit inspection: requires CheckInteractDistance (inspect range = 1)
    if CheckInteractDistance and not CheckInteractDistance(unit, 1) then
        return
    end

    if CanInspect and CanInspect(unit) then
        lastInspectTime[cleanName] = now
        lastInspectedUnit = cleanName
        pcall(NotifyInspect, unit)
    end
end

-- Track local gear and talent updates with GetServerTime() for Inverted Crawler synchronization
GLF:RegisterGameEvent("PLAYER_EQUIPMENT_CHANGED", function()
    GLF.myGearUpdatedAt = GetServerTime()
end)

GLF:RegisterGameEvent("CHARACTER_POINTS_CHANGED", function()
    GLF.myGearUpdatedAt = GetServerTime()
end)

-- Only crawl on deliberate target selection when out of combat (never on erratic mouseover)
GLF:RegisterGameEvent("PLAYER_TARGET_CHANGED", function()
    if UnitExists("target") and UnitIsPlayer("target") and UnitIsFriend("player", "target") then
        TryCrawlUnit("target")
    end
end)

GLF:RegisterGameEvent("INSPECT_READY", function(_, guid)
    if not lastInspectedUnit then return end
    local cleanName = lastInspectedUnit
    lastInspectedUnit = nil

    local targetUnit = nil
    if UnitExists("target") and GLF:IsSamePlayer(GLF:GetUnitFullName("target"), cleanName) then
        targetUnit = "target"
    elseif UnitExists("mouseover") and GLF:IsSamePlayer(GLF:GetUnitFullName("mouseover"), cleanName) then
        targetUnit = "mouseover"
    end

    if not targetUnit then return end

    pcall(function()
        local gear = {}
        for slotId = 1, 19 do
            local link = GetInventoryItemLink(targetUnit, slotId)
            if link then gear[slotId] = link end
        end

        if GLF.db then
            GLF.db.factionrealm = GLF.db.factionrealm or {}
            GLF.db.factionrealm.inspectedGear = GLF.db.factionrealm.inspectedGear or {}
            GLF.db.inspectedGear = GLF.db.factionrealm.inspectedGear
            local _, cls = UnitClass(targetUnit)
            GLF.db.factionrealm.inspectedGear[cleanName] = {
                slots = gear,
                updatedAt = GetServerTime(),
                class = cls,
                level = UnitLevel(targetUnit),
            }
        end
    end)
end)
