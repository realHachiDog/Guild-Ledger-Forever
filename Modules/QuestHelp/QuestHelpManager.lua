-- ============================================================================
-- Guild Ledger: Forever - Modules/QuestHelp/QuestHelpManager.lua
-- Quest & Elite Assistance ("I Need Help") Module
-- Features:
--   1. Quest Log Scanner & Auto-Population
--   2. Peer-to-Peer Sync (QHELP_POST, QHELP_REM, QHELP_SYNC)
--   3. Interactive Screen Toast Notification & Guild Chat Broadcast
--   4. Automatic Quest Completion Resolution (QUEST_TURNED_IN / QUEST_REMOVED)
--   5. Officer / GM De-listing & Clean Moderation
-- ============================================================================

local _, GLF = ...

local QuestHelpManager = {
    lastAnnounceTime = 0,
    _seenToasts = {},
    _lastCorrectionSent = {},
}
GLF:RegisterModule("QuestHelpManager", QuestHelpManager)

local STALE_EXPIRY     = 10800 -- 180 minutes (3 hours) offline TTL (pauses/resets while requester is online)
local TOMBSTONE_EXPIRY = 86400 -- 24 hours tombstone & hard safety cap

-- Canonicalize name using Guild Roster
local function CanonicalMemberName(rawName)
    if not rawName or rawName == "" then return "Unknown" end
    local rMap = GLF:GetAllGuildRosterMap()
    local rInfo = rMap[rawName] or rMap[GLF:ShortName(rawName)]
    return (rInfo and rInfo.name) or GLF:ShortName(rawName)
end

-- ============================================================================
-- Quest Log Scanner
-- Scans player's active Quest Log for dropdown population
-- 100% Non-Mutating & Read-Only: Never calls SelectQuestLogEntry or ExpandQuestHeader,
-- perfectly coexisting with Blizzard's QuestLogFrame and guide addons (ForeverGuide, Polestar, etc.)!
-- ============================================================================
function QuestHelpManager:GetActiveQuestLogEntries()
    local quests = {}
    local currentZoneHeader = "General"

    -- 1. Modern WoW / Forever (C_QuestLog API)
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries then
        local numEntries = C_QuestLog.GetNumQuestLogEntries() or 0
        for i = 1, numEntries do
            local info = C_QuestLog.GetInfo and C_QuestLog.GetInfo(i)
            if info then
                if info.isHeader then
                    currentZoneHeader = info.title or "General"
                elseif info.title and info.title ~= "" then
                    local questID = info.questID or 0
                    local objTexts = {}
                    if C_QuestLog.GetQuestObjectives and questID > 0 then
                        local objs = C_QuestLog.GetQuestObjectives(questID)
                        if objs then
                            for _, obj in ipairs(objs) do
                                if obj.text and obj.text ~= "" then
                                    table.insert(objTexts, obj.text)
                                end
                            end
                        end
                    end

                    local qDesc = ""
                    if C_QuestLog.GetQuestDescription and questID > 0 then
                        qDesc = C_QuestLog.GetQuestDescription(questID) or ""
                    end

                    local isElite = (info.suggestedGroup and info.suggestedGroup > 1) or false
                    table.insert(quests, {
                        index = i,
                        questID = tonumber(questID) or 0,
                        title = info.title,
                        level = tonumber(info.level) or 0,
                        suggestedGroup = tonumber(info.suggestedGroup) or 0,
                        isElite = isElite,
                        isComplete = info.isComplete and true or false,
                        questDesc = qDesc,
                        questObjectives = table.concat(objTexts, "\n"),
                        objectives = objTexts,
                        zone = currentZoneHeader,
                    })
                end
            end
        end
        return quests
    end

    -- 2. Legacy / Classic WoW API (GetNumQuestLogEntries) - Strictly Non-Mutating
    if GetNumQuestLogEntries then
        local numEntries = GetNumQuestLogEntries() or 0
        for i = 1, numEntries do
            local title, level, suggestedGroup, isHeader, isCollapsed, isComplete, frequency, questID
            if GetQuestLogTitle then
                title, level, suggestedGroup, isHeader, isCollapsed, isComplete, frequency, questID = GetQuestLogTitle(i)
            end
            if isHeader then
                currentZoneHeader = title or "General"
            elseif title and title ~= "" then
                local objTexts = {}
                local numLeaderBoards = (GetNumQuestLeaderBoards and GetNumQuestLeaderBoards(i)) or 0
                for objIdx = 1, numLeaderBoards do
                    if GetQuestLogLeaderBoard then
                        local descText, objType, isDone = GetQuestLogLeaderBoard(objIdx, i)
                        if descText and descText ~= "" then
                            table.insert(objTexts, descText)
                        end
                    end
                end

                local isElite = (suggestedGroup and suggestedGroup > 1) or false
                table.insert(quests, {
                    index = i,
                    questID = tonumber(questID) or 0,
                    title = title,
                    level = tonumber(level) or 0,
                    suggestedGroup = tonumber(suggestedGroup) or 0,
                    isElite = isElite,
                    isComplete = isComplete and true or false,
                    questDesc = "",
                    questObjectives = table.concat(objTexts, "\n"),
                    objectives = objTexts,
                    zone = currentZoneHeader,
                })
            end
        end
        return quests
    end

    return quests
end

-- ============================================================================
-- Data Accessors
-- ============================================================================
function QuestHelpManager:GetActiveRequests()
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.questHelp then
        return {}
    end
    gdb.questHelp.activeRequests = gdb.questHelp.activeRequests or {}
    gdb.questHelp.removedTimestamps = gdb.questHelp.removedTimestamps or {}

    local list = {}
    local now = GetServerTime()

    -- Prune expired tombstones (> 24h)
    for rName, remTs in pairs(gdb.questHelp.removedTimestamps) do
        if type(remTs) ~= "number" or (now - remTs) >= TOMBSTONE_EXPIRY then
            gdb.questHelp.removedTimestamps[rName] = nil
        end
    end

    for reqKey, req in pairs(gdb.questHelp.activeRequests) do
        local remTs = gdb.questHelp.removedTimestamps[reqKey]
        -- Also purge corrupted ghost entries relayed by older <= v1.7.4 peers (empty title/note/questID + Lv 1)
        local isGhost = req and (req.questTitle == "Need Help" or req.questTitle == "")
            and (tonumber(req.level) or 1) <= 1 and (tonumber(req.questID) or 0) == 0
            and (req.note == nil or req.note == "")
        if req and not isGhost and req.updatedAt and (not remTs or remTs < req.updatedAt) then
            -- Offline-triggered 180m TTL: stays alive while requester is online; resets if they come back within 3h!
            local rInfo = GLF.FindGuildMemberInfo and GLF:FindGuildMemberInfo(req.requester or reqKey)
            local isExpired = false
            if (now - req.updatedAt) >= TOMBSTONE_EXPIRY then
                isExpired = true -- 24h hard safety cap
            elseif rInfo then
                if rInfo.online then
                    req.offlineSince = nil -- Online: pause & reset offline TTL
                else
                    if not req.offlineSince then
                        -- If we just noticed them offline, start TTL from now (or updatedAt if already older)
                        req.offlineSince = math.max(req.updatedAt, now)
                        if (now - req.updatedAt) >= STALE_EXPIRY then
                            req.offlineSince = req.updatedAt
                        end
                    end
                    if (now - req.offlineSince) >= STALE_EXPIRY then
                        isExpired = true
                    end
                end
            elseif (now - req.updatedAt) >= STALE_EXPIRY then
                isExpired = true -- Not in roster -> standard 180m TTL
            end

            if not isExpired then
                -- Enrich level/class from live Guild Roster if missing or stale
                if rInfo then
                    if rInfo.level and rInfo.level > 0 and (not req.level or req.level <= 1) then
                        req.level = rInfo.level
                    end
                    if rInfo.class and rInfo.class ~= "" and (not req.class or req.class == "") then
                        req.class = rInfo.class
                    end
                end
                table.insert(list, req)
            else
                gdb.questHelp.activeRequests[reqKey] = nil
            end
        else
            gdb.questHelp.activeRequests[reqKey] = nil
        end
    end

    -- Sort: newest first
    table.sort(list, function(a, b)
        return (a.createdAt or 0) > (b.createdAt or 0)
    end)

    return list
end

function QuestHelpManager:GetMyActiveRequest()
    local myName = CanonicalMemberName(GLF:GetPlayerShortName())
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.questHelp or not gdb.questHelp.activeRequests then
        return nil
    end
    return gdb.questHelp.activeRequests[myName]
end

-- ============================================================================
-- Post / Update Help Request
-- ============================================================================
function QuestHelpManager:PostHelpRequest(data)
    if not data then return false, "No data provided" end

    local myName = CanonicalMemberName(GLF:GetPlayerShortName())
    local _, myClass = UnitClass("player")
    local myLevel = UnitLevel("player") or 1
    local now = GetServerTime()

    local gdb = GLF:GetGuildDB()
    gdb.questHelp = gdb.questHelp or { activeRequests = {} }
    gdb.questHelp.activeRequests = gdb.questHelp.activeRequests or {}

    -- Truncate note strictly to 180 chars
    local cleanNote = tostring(data.note or "")
    if string.len(cleanNote) > 180 then
        cleanNote = string.sub(cleanNote, 1, 180)
    end

    local existing = gdb.questHelp.activeRequests[myName]
    local createdAt = (existing and existing.createdAt) or now

    local record = {
        requester = myName,
        class = myClass or "WARRIOR",
        level = myLevel,
        questID = tonumber(data.questID) or 0,
        questTitle = tostring(data.questTitle or "Need Help"),
        questLevel = tonumber(data.questLevel) or myLevel,
        isElite = data.isElite and true or false,
        suggestedGroup = tonumber(data.suggestedGroup) or 0,
        zone = tostring(data.zone or GetZoneText() or ""),
        category = tostring(data.category or "GENERAL"),
        note = cleanNote,
        status = "OPEN",
        createdAt = createdAt,
        updatedAt = now,
        questDesc = tostring(data.questDesc or ""),
        questObjectives = tostring(data.questObjectives or ""),
    }

    gdb.questHelp.activeRequests[myName] = record
    gdb.questHelp.removedTimestamps = gdb.questHelp.removedTimestamps or {}
    gdb.questHelp.removedTimestamps[myName] = nil
    gdb.syncState.questHelpRev = (gdb.syncState.questHelpRev or 0) + 1

    -- Broadcast to Guild peers
    self:BroadcastPost(record)

    -- Show screen toast immediately for local player too!
    self:ShowHelpToast(record, false)

    -- Automatically announce to Guild Chat on initial post
    self:AnnounceToGuild(myName, true)

    GLF:Emit("GLF_QUEST_HELP_UPDATED")
    return true, record
end

-- ============================================================================
-- Remove / Resolve Help Request
-- ============================================================================
function QuestHelpManager:RemoveRequest(requesterName, reason)
    requesterName = CanonicalMemberName(requesterName or GLF:GetPlayerShortName())
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.questHelp or not gdb.questHelp.activeRequests then
        return
    end

    if gdb.questHelp.activeRequests[requesterName] then
        local now = GetServerTime()
        gdb.questHelp.activeRequests[requesterName] = nil
        gdb.questHelp.removedTimestamps = gdb.questHelp.removedTimestamps or {}
        gdb.questHelp.removedTimestamps[requesterName] = now
        gdb.syncState.questHelpRev = (gdb.syncState.questHelpRev or 0) + 1

        -- Broadcast removal
        local wireData = {
            requester = requesterName,
            reason = tostring(reason or "resolved"),
            timestamp = now,
        }
        if GLF.SyncEngine then
            local payload = GLF.SyncEngine:EncodeMap(wireData)
            GLF.SyncEngine:QueueMessage("QHELP_REM", payload, "GUILD")
        end

        GLF:Emit("GLF_QUEST_HELP_UPDATED")

        if requesterName == CanonicalMemberName(GLF:GetPlayerShortName()) then
            if reason == "turned_in" then
                GLF:Print("|cff38D975[I need help]|r Quest completed! Your help request has been automatically resolved.")
            else
                GLF:Print("|cff38D975[I need help]|r Your help request was marked as resolved.")
            end
        else
            GLF:Print(string.format("|cff8892A0[I need help]|r Help request for |cffFFD700%s|r removed.", requesterName))
        end
    end
end

-- ============================================================================
-- Wire Broadcast & Network Sync
-- ============================================================================
function QuestHelpManager:BroadcastPost(record)
    if not GLF.SyncEngine or not record then return end

    local wire = {
        requester = record.requester,
        class = record.class,
        level = record.level,
        questID = record.questID,
        questTitle = record.questTitle,
        questLevel = record.questLevel,
        isElite = record.isElite,
        suggestedGroup = record.suggestedGroup,
        zone = record.zone,
        category = record.category,
        note = record.note,
        status = record.status,
        createdAt = record.createdAt,
        updatedAt = record.updatedAt,
        -- questDesc and questObjectives intentionally omitted over the wire to keep QHELP within 1 single chunk!
    }

    local payload = GLF.SyncEngine:EncodeMap(wire)
    GLF.SyncEngine:QueueMessage("QHELP_POST", payload, "GUILD")
end

function QuestHelpManager:OnSyncMessage(msgType, data, sender)
    if not data or not sender then return end

    local gdb = GLF:GetGuildDB()
    if not gdb then return end
    gdb.questHelp = gdb.questHelp or { activeRequests = {}, removedTimestamps = {} }
    gdb.questHelp.activeRequests = gdb.questHelp.activeRequests or {}
    gdb.questHelp.removedTimestamps = gdb.questHelp.removedTimestamps or {}

    local myName = CanonicalMemberName(GLF:GetPlayerShortName())
    local cleanSender = CanonicalMemberName(sender)
    local now = GetServerTime()

    if msgType == "QHELP_POST" then
        -- 0. Reject corrupted/empty ghost payloads (e.g. relayed by <= v1.7.4 peers that failed to decode GLF2 ~Z frames)
        if not data.requester and not data.questTitle and not data.level and not data.updatedAt then
            return
        end
        local rawTitle = tostring(data.questTitle or "")
        local rawNote  = tostring(data.note or "")
        local rawLevel = tonumber(data.level) or 0
        local rawQID   = tonumber(data.questID) or 0
        if (rawTitle == "" or rawTitle == "Need Help") and rawNote == "" and rawLevel <= 1 and rawQID == 0 then
            return
        end

        local requester = CanonicalMemberName(data.requester or sender)
        local recUpdated = tonumber(data.updatedAt) or now
        local recCreated = tonumber(data.createdAt) or recUpdated

        -- 1. Drop expired requests (> 180m old)
        if (now - recUpdated) >= STALE_EXPIRY then
            return
        end

        -- 2. Authoritative Self-Protection: Never let a stale peer resurrect OUR OWN closed request!
        if requester == myName and cleanSender ~= myName and not gdb.questHelp.activeRequests[myName] then
            local remTs = math.max(gdb.questHelp.removedTimestamps[myName] or 0, now)
            gdb.questHelp.removedTimestamps[myName] = remTs
            -- Broadcast a corrective QHELP_REM (throttled to once every 30s) to purge stale peers
            local lastCorr = self._lastCorrectionSent[myName] or 0
            if GLF.SyncEngine and (GetTime() - lastCorr) > 30 then
                self._lastCorrectionSent[myName] = GetTime()
                local payload = GLF.SyncEngine:EncodeMap({
                    requester = myName,
                    reason = "resolved",
                    timestamp = remTs,
                })
                GLF.SyncEngine:QueueMessage("QHELP_REM", payload, "GUILD")
            end
            return
        end

        -- 3. Tombstone Protection: Reject any post older than or equal to a known removal timestamp
        local knownRemTs = gdb.questHelp.removedTimestamps[requester]
        if knownRemTs and knownRemTs >= recUpdated then
            -- If we have authority (owner or officer), whisper a corrective QHELP_REM back to stale sender
            if cleanSender ~= myName and GLF.SyncEngine and (requester == myName or GLF:IsNameOfficerOrGM(myName)) then
                local corrKey = requester .. ":" .. cleanSender
                local lastCorr = self._lastCorrectionSent[corrKey] or 0
                if (GetTime() - lastCorr) > 30 then
                    self._lastCorrectionSent[corrKey] = GetTime()
                    local payload = GLF.SyncEngine:EncodeMap({
                        requester = requester,
                        reason = "resolved",
                        timestamp = knownRemTs,
                    })
                    GLF.SyncEngine:QueueMessage("QHELP_REM", payload, "WHISPER", sender)
                end
            end
            return
        end

        -- 4. Never overwrite a newer local version with an older sync packet
        local existing = gdb.questHelp.activeRequests[requester]
        if existing and (existing.updatedAt or 0) > recUpdated then
            return
        end

        local rInfo = GLF.FindGuildMemberInfo and GLF:FindGuildMemberInfo(requester)
        local parsedLevel = tonumber(data.level) or (existing and existing.level) or (rInfo and rInfo.level) or 1
        if parsedLevel <= 1 and rInfo and rInfo.level and rInfo.level > 1 then
            parsedLevel = rInfo.level
        end
        local parsedClass = data.class or (existing and existing.class) or (rInfo and rInfo.class) or "WARRIOR"

        local record = {
            requester = requester,
            class = parsedClass,
            level = parsedLevel,
            questID = tonumber(data.questID) or 0,
            questTitle = data.questTitle or "Need Help",
            questLevel = tonumber(data.questLevel) or parsedLevel,
            isElite = (data.isElite == true or data.isElite == "true" or data.isElite == "1"),
            suggestedGroup = tonumber(data.suggestedGroup) or 0,
            zone = data.zone or "",
            category = data.category or "GENERAL",
            note = data.note or "",
            status = data.status or "OPEN",
            createdAt = recCreated,
            updatedAt = recUpdated,
            questDesc = data.questDesc or (existing and existing.questDesc) or "",
            questObjectives = data.questObjectives or (existing and existing.questObjectives) or "",
        }

        local isNew = (existing == nil)
        gdb.questHelp.activeRequests[requester] = record

        -- Show interactive screen toast for peers if new request (and not an old sync > 5 min old)
        if isNew and requester ~= myName and (now - recCreated) < 300 then
            local toastKey = requester .. ":" .. tostring(record.createdAt)
            if not self._seenToasts[toastKey] then
                self._seenToasts[toastKey] = true
                self:ShowHelpToast(record)
            end
        end

        GLF:Emit("GLF_QUEST_HELP_UPDATED")

    elseif msgType == "QHELP_REM" then
        local requester = CanonicalMemberName(data.requester or sender)
        local remTs = tonumber(data.timestamp) or now

        -- Authority check: Only the requester themselves, or an Officer/GM can remove a help request!
        local isOwner = (cleanSender == requester)
        local isOfficer = GLF:IsNameOfficerOrGM(cleanSender)
        if not isOwner and not isOfficer then
            GLF:Debug(string.format("[QuestHelp] Unauthorized QHELP_REM rejected from %s for %s", tostring(cleanSender), tostring(requester)))
            return
        end

        -- Always record the tombstone even if activeRequests[requester] was already nil
        local prevTs = gdb.questHelp.removedTimestamps[requester] or 0
        if remTs > prevTs then
            gdb.questHelp.removedTimestamps[requester] = remTs
        end

        local cur = gdb.questHelp.activeRequests[requester]
        if cur and remTs >= (cur.updatedAt or 0) then
            gdb.questHelp.activeRequests[requester] = nil
            GLF:Emit("GLF_QUEST_HELP_UPDATED")
        end

    elseif msgType == "QHELP_SYNC" then
        if data and data.req == "1" then
            -- A peer is requesting active quest help listings upon login
            if GLF.SyncEngine and GLF.SyncEngine:IsDesignatedResponder(sender) then
                local count = 0
                for reqName, record in pairs(gdb.questHelp.activeRequests) do
                    local remTs = gdb.questHelp.removedTimestamps[reqName]
                    if record and record.updatedAt and (now - record.updatedAt) < STALE_EXPIRY and (not remTs or remTs < record.updatedAt) then
                        count = count + 1
                        C_Timer.After(count * 0.3, function()
                            local payload = GLF.SyncEngine:EncodeMap({
                                requester = record.requester,
                                class = record.class or "WARRIOR",
                                level = tostring(record.level or 1),
                                questID = tostring(record.questID or 0),
                                questTitle = record.questTitle or "Need Help",
                                questLevel = tostring(record.questLevel or 1),
                                isElite = record.isElite and "1" or "0",
                                suggestedGroup = tostring(record.suggestedGroup or 0),
                                zone = record.zone or "",
                                category = record.category or "GENERAL",
                                note = record.note or "",
                                status = record.status or "OPEN",
                                createdAt = tostring(record.createdAt or 0),
                                updatedAt = tostring(record.updatedAt or 0),
                            })
                            GLF.SyncEngine:QueueMessage("QHELP_POST", payload, "WHISPER", sender)
                        end)
                    end
                end

                -- Also send recent tombstones (if we are owner or officer) to purge zombie requests on the joining peer
                local amOfficer = GLF:IsNameOfficerOrGM(myName)
                for rName, remTs in pairs(gdb.questHelp.removedTimestamps) do
                    if type(remTs) == "number" and (now - remTs) < TOMBSTONE_EXPIRY and (rName == myName or amOfficer) then
                        count = count + 1
                        C_Timer.After(count * 0.3, function()
                            local payload = GLF.SyncEngine:EncodeMap({
                                requester = rName,
                                reason = "resolved",
                                timestamp = remTs,
                            })
                            GLF.SyncEngine:QueueMessage("QHELP_REM", payload, "WHISPER", sender)
                        end)
                    end
                end
            end
        end
        GLF:Emit("GLF_QUEST_HELP_UPDATED")
    end
end

-- ============================================================================
-- Guild Chat Announcement (Strict [I need help] prefix as requested!)
-- ============================================================================
function QuestHelpManager:GetAnnounceCooldownRemaining()
    local now = GetTime()
    local elapsed = now - (self.lastAnnounceTime or 0)
    if elapsed < 60 then
        return math.ceil(60 - elapsed)
    end
    return 0
end

function QuestHelpManager:AnnounceToGuild(requesterName, isInitialPost)
    requesterName = CanonicalMemberName(requesterName or GLF:GetPlayerShortName())
    local myName = CanonicalMemberName(GLF:GetPlayerShortName())
    if requesterName ~= myName then
        GLF:Print("|cffF56565[I need help]|r You can only repost your own help request.")
        return
    end

    local gdb = GLF:GetGuildDB()
    local req = gdb and gdb.questHelp and gdb.questHelp.activeRequests and gdb.questHelp.activeRequests[myName]
    if not req then
        GLF:Print("|cffF56565[I need help]|r You don't have an active help request to announce.")
        return
    end

    local now = GetTime()
    if not isInitialPost and (now - self.lastAnnounceTime) < 60 then
        local remaining = math.ceil(60 - (now - self.lastAnnounceTime))
        GLF:Print(string.format("|cffFFD700[I need help]|r Repost on cooldown (%ds remaining).", remaining))
        return
    end

    if not IsInGuild() then
        if not isInitialPost then
            GLF:Print("|cffF56565[I need help]|r You must be in a guild to announce.")
        end
        return
    end

    self.lastAnnounceTime = now

    local eliteTag = req.isElite and " Elite" or ""
    local qInfo = string.format("%s (Lv %d%s)", req.questTitle, req.questLevel, eliteTag)
    local zInfo = (req.zone and req.zone ~= "") and req.zone or "Somewhere"
    local notePart = (req.note and req.note ~= "") and string.format("\"%s\" - ", req.note) or ""

    -- Format requested: Starts with [I need help]
    local msg = string.format("[I need help] %s needs help with [%s] in %s! %sType /glf to assist!",
        myName, qInfo, zInfo, notePart)

    pcall(SendChatMessage, msg, "GUILD")
    if isInitialPost then
        GLF:Print("|cff38D975[I need help]|r Request posted and announced to Guild Chat!")
    else
        GLF:Print("|cff38D975[I need help]|r Reposted help request to Guild Chat!")
    end
end

-- ============================================================================
-- Interactive Screen Toast Notification Card
-- Uses icon: Interface\Icons\inv_first_aid_70_medicalkit
-- ============================================================================
function QuestHelpManager:GetOrCreateToast()
    if self.toastFrame then return self.toastFrame end

    local toast = CreateFrame("Button", "GuildLedgerForeverQuestHelpToast", UIParent)
    toast:SetSize(340, 84)
    toast:SetFrameStrata("DIALOG")
    toast:SetToplevel(true)
    toast:SetClampedToScreen(true)
    toast:SetMovable(true)
    toast:EnableMouse(true)
    toast:RegisterForDrag("LeftButton")

    toast:SetScript("OnDragStart", toast.StartMoving)
    toast:SetScript("OnDragStop", function(selfFrame)
        selfFrame:StopMovingOrSizing()
        local point, _, relPoint, xOfs, yOfs = selfFrame:GetPoint(1)
        if GLF.db then
            GLF.db.settings = GLF.db.settings or {}
            GLF.db.settings.questHelpToastPosition = {
                point = point or "TOP",
                relPoint = relPoint or "TOP",
                x = xOfs or 0,
                y = yOfs or -220,
            }
        end
    end)

    GLF.UI.Theme:ApplyPanelStyle(toast, { 0.08, 0.09, 0.12, 0.96 }, GLF.UI.Theme.borderGold)

    -- Medical kit icon
    local icon = toast:CreateTexture(nil, "OVERLAY")
    icon:SetSize(28, 28)
    icon:SetPoint("TOPLEFT", toast, "TOPLEFT", 10, -10)
    icon:SetTexture("Interface\\Icons\\inv_first_aid_70_medicalkit")
    toast.icon = icon

    -- Title: I NEED HELP
    local title = toast:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    if GLF.UI and GLF.UI.Theme and GLF.UI.Theme.ApplyFont then GLF.UI.Theme:ApplyFont(title, 12) end
    title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, 2)
    title:SetText("|cffE5B842I NEED HELP!|r")

    -- Close Button (X)
    local closeBtn = GLF.UI.Widgets:CreateButton(toast, "X", 20, 18, function()
        toast:Hide()
        toast:SetScript("OnUpdate", nil)
    end)
    closeBtn:SetPoint("TOPRIGHT", toast, "TOPRIGHT", -8, -8)

    -- Line 1: Requester & Level
    local reqLine = toast:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
    if GLF.UI and GLF.UI.Theme and GLF.UI.Theme.ApplyFont then GLF.UI.Theme:ApplyFont(reqLine, 11) end
    reqLine:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", 0, -4)
    reqLine:SetPoint("RIGHT", toast, "RIGHT", -92, 0)
    reqLine:SetJustifyH("LEFT")
    reqLine:SetWordWrap(false)
    toast.reqLine = reqLine

    -- Line 2: Quest & Zone
    local questLine = toast:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if GLF.UI and GLF.UI.Theme and GLF.UI.Theme.ApplyFont then GLF.UI.Theme:ApplyFont(questLine, 11) end
    questLine:SetPoint("TOPLEFT", reqLine, "BOTTOMLEFT", 0, -2)
    questLine:SetPoint("RIGHT", toast, "RIGHT", -92, 0)
    questLine:SetJustifyH("LEFT")
    questLine:SetWordWrap(false)
    toast.questLine = questLine

    -- Action Button: [ View / Assist ]
    local viewBtn = GLF.UI.Widgets:CreateButton(toast, "Assist", 80, 22, function()
        toast:Hide()
        toast:SetScript("OnUpdate", nil)
        if GLF.UI and GLF.UI.ToggleMainWindow then
            GLF.UI:ToggleMainWindow("QUEST_HELP")
        end
    end, true)
    viewBtn:SetPoint("BOTTOMRIGHT", toast, "BOTTOMRIGHT", -8, 8)
    toast.viewBtn = viewBtn

    -- Hover pause behavior
    toast:SetScript("OnEnter", function(selfFrame)
        selfFrame.isHovered = true
        selfFrame:SetAlpha(1.0)
    end)
    toast:SetScript("OnLeave", function(selfFrame)
        selfFrame.isHovered = false
    end)

    if GLF.UI and GLF.UI.Theme and GLF.UI.Theme.ApplyFontToHierarchy then
        GLF.UI.Theme:ApplyFontToHierarchy(toast)
    end

    self.toastFrame = toast
    return toast
end

function QuestHelpManager:ShowHelpToast(record, isTest)
    if not record then return end
    if not isTest and GLF.db and GLF.db.settings and GLF.db.settings.questHelpToastEnabled == false then
        return
    end

    -- Automatically suppress Quest Help toasts while player is inside an instance (Dungeon, Raid, BG)
    if not isTest and GLF.IsPlayerInInstance and GLF:IsPlayerInInstance() then
        GLF:Debug("QuestHelp: Toast suppressed because player is currently inside an instance.")
        return
    end

    local toast = self:GetOrCreateToast()
    toast:ClearAllPoints()
    local pos = GLF.db and GLF.db.settings and GLF.db.settings.questHelpToastPosition
    if pos and pos.point and pos.x and pos.y then
        toast:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x, pos.y)
    else
        toast:SetPoint("TOP", UIParent, "TOP", 0, -220) -- Positioned below LFG toast
    end

    local colorizedName = GLF.UI.Theme:ColorizeClass(record.requester or "Guildmate", record.class or "WARRIOR")
    toast.reqLine:SetText(string.format("%s |cff8892A0(Lv %d)|r", colorizedName, record.level or 1))

    local eliteTag = record.isElite and "|cffFF7D0A[Elite]|r " or ""
    local qTitle = record.questTitle or "Quest Assistance"
    local zoneStr = (record.zone and record.zone ~= "") and (" in " .. record.zone) or ""
    toast.questLine:SetText(string.format("%s|cffFFD700%s|r|cff8892A0%s|r", eliteTag, qTitle, zoneStr))

    -- Auto-fade countdown (8 seconds)
    toast.remainingTime = 8.0
    toast.isHovered = false
    toast:SetAlpha(1.0)
    toast:Show()
    toast:Raise()

    toast:SetScript("OnUpdate", function(selfFrame, elapsed)
        if selfFrame.isHovered then return end
        selfFrame.remainingTime = (selfFrame.remainingTime or 8.0) - elapsed
        if selfFrame.remainingTime <= 1.0 and selfFrame.remainingTime > 0 then
            selfFrame:SetAlpha(math.max(0, selfFrame.remainingTime))
        elseif selfFrame.remainingTime <= 0 then
            selfFrame:Hide()
            selfFrame:SetScript("OnUpdate", nil)
        end
    end)

    -- Sound Alert
    if PlaySound and GLF.db and GLF.db.settings and GLF.db.settings.soundAlerts then
        pcall(PlaySound, SOUNDKIT and SOUNDKIT.TELL_MESSAGE or 3081)
    end
end

-- ============================================================================
-- Debug / Interactive In-Game Tester
-- ============================================================================
function QuestHelpManager:TestToast()
    local myName = CanonicalMemberName(GLF:GetPlayerShortName())
    local _, myClass = UnitClass("player")
    local sample = {
        requester = myName,
        class = myClass or "WARRIOR",
        level = UnitLevel("player") or 32,
        questID = 1234,
        questTitle = "Morbent Fel",
        questLevel = 32,
        isElite = true,
        suggestedGroup = 3,
        zone = "Duskwood",
        category = "ELITE",
        note = "Waiting right outside the crypt entrance! Need healer & dps!",
        status = "OPEN",
        createdAt = GetServerTime(),
        updatedAt = GetServerTime(),
    }
    self:ShowHelpToast(sample, true)
    GLF:Print("|cff38D975[I need help]|r Test help toast notification displayed!")
end

function QuestHelpManager:RequestSync()
    if not IsInGuild() or not GLF.SyncEngine then return end
    local payload = GLF.SyncEngine:EncodeMap({ req = "1" })
    GLF.SyncEngine:QueueMessage("QHELP_SYNC", payload, "GUILD")
end

-- ============================================================================
-- Automated Auto-Resolve: Quest Event Listener
-- Automatically clears the help card when the player turns in or completes quest!
-- ============================================================================
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("QUEST_TURNED_IN")
eventFrame:RegisterEvent("QUEST_REMOVED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")

local hasSyncedOnLogin = false
eventFrame:SetScript("OnEvent", function(self, event, arg1, arg2)
    if event == "PLAYER_ENTERING_WORLD" then
        if not hasSyncedOnLogin then
            hasSyncedOnLogin = true
            C_Timer.After(4.5, function()
                QuestHelpManager:RequestSync()
            end)
        end
        return
    end

    local myReq = QuestHelpManager:GetMyActiveRequest()
    if not myReq then return end

    if event == "QUEST_TURNED_IN" then
        local questID = tonumber(arg1)
        if questID and myReq.questID and myReq.questID == questID then
            QuestHelpManager:RemoveRequest(nil, "turned_in")
        end
    elseif event == "QUEST_REMOVED" then
        local questID = tonumber(arg1)
        if questID and myReq.questID and myReq.questID == questID then
            -- Check if quest was completed or simply abandoned
            QuestHelpManager:RemoveRequest(nil, "quest_removed")
        end
    end
end)
