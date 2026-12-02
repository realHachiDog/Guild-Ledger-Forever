-- ============================================================================
-- Guild Ledger: Forever - Modules/DungeonFinder/ScheduledRunsManager.lua
-- Pre-scheduled Dungeon & PvP Runs with Role Sign-Ups, GLF2 P2P Sync & WoW Calendar Export
-- ============================================================================

local _, GLF = ...

local ScheduledRunsManager = {}
GLF:RegisterModule("ScheduledRunsManager", ScheduledRunsManager)

-- Anti-spam limit: regular members may create up to 3 active future runs
local MAX_REGULAR_ACTIVE_RUNS = 3

-- Auto-prune limits
local PRUNE_EXPIRED_RUN_AGE = 86400   -- 24 hours after start time
local PRUNE_TOMBSTONE_AGE   = 172800  -- 48 hours after deletion

-- ============================================================================
-- Data Store Access & Initialization
-- ============================================================================
function ScheduledRunsManager:GetRunsStore()
    if not GLF.db then return {} end
    GLF.db.factionrealm = GLF.db.factionrealm or {}
    GLF.db.factionrealm.scheduledRuns = GLF.db.factionrealm.scheduledRuns or {}
    return GLF.db.factionrealm.scheduledRuns
end

-- Canonicalize member names using Roster map
local function CanonicalName(rawName)
    if not rawName or rawName == "" then return "Unknown" end
    if GLF.CanonicalMemberName then
        return GLF:CanonicalMemberName(rawName)
    end
    return GLF:ShortName(rawName)
end

-- ============================================================================
-- Auto-Pruning
-- ============================================================================
function ScheduledRunsManager:AutoPrune()
    local store = self:GetRunsStore()
    local now = GetServerTime()
    if not now or now <= 0 then now = time() end

    local pruned = false
    for id, run in pairs(store) do
        if run.deleted then
            if (now - (run.updatedAt or 0)) > PRUNE_TOMBSTONE_AGE then
                store[id] = nil
                pruned = true
            end
        else
            if (now - (run.startTime or 0)) > PRUNE_EXPIRED_RUN_AGE then
                -- Expired run: mark as deleted tombstone or remove
                store[id] = nil
                pruned = true
            end
        end
    end

    if pruned then
        GLF:Emit("GLF_SCHEDULED_RUNS_UPDATED")
    end
end

-- ============================================================================
-- Query Helpers
-- ============================================================================
function ScheduledRunsManager:GetActiveRuns(categoryFilter)
    local store = self:GetRunsStore()
    local now = GetServerTime()
    if not now or now <= 0 then now = time() end

    local list = {}
    for _, run in pairs(store) do
        if not run.deleted then
            -- Keep runs that started at most 3 hours ago or are upcoming
            if (run.startTime or 0) >= (now - 10800) then
                if not categoryFilter or categoryFilter == "ALL" or run.category == categoryFilter then
                    table.insert(list, run)
                end
            end
        end
    end

    table.sort(list, function(a, b)
        return (a.startTime or 0) < (b.startTime or 0)
    end)

    return list
end

function ScheduledRunsManager:GetRunById(eventId)
    if not eventId then return nil end
    local store = self:GetRunsStore()
    return store[eventId]
end

function ScheduledRunsManager:CountActiveCreatedRunsBy(charName)
    local store = self:GetRunsStore()
    local now = GetServerTime()
    if not now or now <= 0 then now = time() end
    local count = 0
    local cTarget = CanonicalName(charName)

    for _, run in pairs(store) do
        if not run.deleted and (run.startTime or 0) >= now then
            if CanonicalName(run.creator) == cTarget then
                count = count + 1
            end
        end
    end
    return count
end

-- Calculate role composition & counts for a run
function ScheduledRunsManager:GetRunRoleSummary(run)
    if not run or not run.signups then
        return { tank = 0, heal = 0, dps = 0, confirmed = 0, tentative = 0, standby = 0, total = 0 }
    end

    local sum = {
        tank = 0, heal = 0, dps = 0,
        confirmed = 0, tentative = 0, standby = 0,
        total = 0,
    }

    for _, s in pairs(run.signups) do
        if s.status == "CONFIRMED" then
            sum.confirmed = sum.confirmed + 1
            if s.role == "TANK" then sum.tank = sum.tank + 1
            elseif s.role == "HEAL" then sum.heal = sum.heal + 1
            else sum.dps = sum.dps + 1 end
        elseif s.status == "TENTATIVE" then
            sum.tentative = sum.tentative + 1
        elseif s.status == "STANDBY" then
            sum.standby = sum.standby + 1
        end
        sum.total = sum.total + 1
    end

    return sum
end

-- Determine intelligent default role for a character based on class
function ScheduledRunsManager:GetDefaultRoleForClass(classFile)
    local cls = string.upper(classFile or "WARRIOR")
    if cls == "PRIEST" then
        return "HEAL"
    elseif cls == "WARRIOR" then
        return "TANK"
    elseif cls == "PALADIN" or cls == "DRUID" or cls == "SHAMAN" then
        return "HEAL"
    end
    return "DPS"
end

-- ============================================================================
-- CRUD & Sign-Up Management
-- ============================================================================
function ScheduledRunsManager:CreateRun(category, activityKey, activityName, startTime, maxSize, note)
    local now = GetServerTime()
    if not now or now <= 0 then now = time() end

    local myName = CanonicalName(GLF:GetPlayerShortName())
    local _, myClass = UnitClass("player")
    myClass = myClass or "WARRIOR"

    -- Anti-spam limit for non-officers
    if not GLF:IsPlayerOfficerOrGM() then
        local activeCount = self:CountActiveCreatedRunsBy(myName)
        if activeCount >= MAX_REGULAR_ACTIVE_RUNS then
            return false, string.format("You already have %d active scheduled runs. Please wait for an existing run to complete or cancel it.", activeCount)
        end
    end

    category = (category == "PVP") and "PVP" or "DUNGEON"
    local cap = 5
    if category == "DUNGEON" then
        cap = 5 -- Strictly 5-man for dungeons
    else
        cap = tonumber(maxSize) or 10 -- 10 (WSG), 15 (AB), or custom for PvP
    end

    if not startTime or startTime <= (now - 300) then
        return false, "Start time must be in the future."
    end

    local cleanCreator = string.gsub(myName, "%s+", "")
    local eventId = string.format("%s_%d", cleanCreator, now)

    local myDefaultRole = self:GetDefaultRoleForClass(myClass)

    local newRun = {
        id = eventId,
        category = category,
        activityKey = activityKey or "RUN",
        dungeon = activityName or "Guild Run",
        startTime = startTime,
        creator = myName,
        maxSize = cap,
        note = string.sub(note or "", 1, 60),
        updatedAt = now,
        deleted = false,
        signups = {
            [myName] = {
                role = myDefaultRole,
                status = "CONFIRMED",
                class = myClass,
                updatedAt = now,
            },
        },
    }

    local store = self:GetRunsStore()
    store[eventId] = newRun

    -- Broadcast to Guild via GLF2 wire
    self:BroadcastRunUpsert(newRun)
    self:BroadcastSignUp(eventId, myName, myDefaultRole, "CONFIRMED", myClass, now)

    GLF:Emit("GLF_SCHEDULED_RUNS_UPDATED")
    GLF:Print(string.format("|cff38D975[Scheduled Run Created]|r %s for %s.", newRun.dungeon, date("%b %d %H:%M", startTime)))
    return true, newRun
end

function ScheduledRunsManager:DeleteRun(eventId)
    local run = self:GetRunById(eventId)
    if not run then return false, "Run not found." end

    local myName = CanonicalName(GLF:GetPlayerShortName())
    local isCreator = (CanonicalName(run.creator) == myName)
    local isOfficer = GLF:IsPlayerOfficerOrGM()

    if not isCreator and not isOfficer then
        return false, "Only the creator or an Officer can cancel this run."
    end

    local now = GetServerTime()
    if not now or now <= 0 then now = time() end

    run.deleted = true
    run.updatedAt = now

    -- Also remove from native calendar if present and player is creator/officer
    pcall(function()
        if self:RemoveFromNativeCalendar(run) then
            GLF:Print(string.format("|cffF56565[WoW Calendar]|r Removed |cffFFD700%s|r from the native guild calendar.", run.dungeon))
        end
    end)

    self:BroadcastRunDelete(eventId, myName, now)
    GLF:Emit("GLF_SCHEDULED_RUNS_UPDATED")
    GLF:Print(string.format("|cffF56565[Scheduled Run Cancelled]|r %s has been cancelled.", run.dungeon))
    return true
end

function ScheduledRunsManager:SignUp(eventId, role, status, customCharName)
    local run = self:GetRunById(eventId)
    if not run or run.deleted then return false, "Run not found or cancelled." end

    local charName = CanonicalName(customCharName or GLF:GetPlayerShortName())
    local _, myClass = UnitClass("player")
    local charClass = myClass or "WARRIOR"

    -- Lookup class from alt manager or roster if customCharName specified
    if customCharName and GLF.Modules.AltManager and GLF.Modules.AltManager.GetAltCharacterClass then
        local foundCls = GLF.Modules.AltManager:GetAltCharacterClass(charName)
        if foundCls then charClass = foundCls end
    end

    role = (role == "TANK" or role == "HEAL") and role or "DPS"
    status = (status == "TENTATIVE" or status == "STANDBY") and status or "CONFIRMED"

    -- Auto-check capacity: if CONFIRMED but group is full, demote to STANDBY
    if status == "CONFIRMED" then
        local sum = self:GetRunRoleSummary(run)
        local existingSignup = run.signups and run.signups[charName]
        local isAlreadyConfirmed = existingSignup and (existingSignup.status == "CONFIRMED")
        if not isAlreadyConfirmed and sum.confirmed >= run.maxSize then
            status = "STANDBY"
            GLF:Print(string.format("|cffFFD700[Run Full]|r %s is already at capacity (%d/%d). You have been placed on |cff66CCFFSTANDBY|r.", run.dungeon, run.maxSize, run.maxSize))
        end
    end

    local now = GetServerTime()
    if not now or now <= 0 then now = time() end

    run.signups = run.signups or {}
    run.signups[charName] = {
        role = role,
        status = status,
        class = charClass,
        updatedAt = now,
    }
    run.updatedAt = now

    self:BroadcastSignUp(eventId, charName, role, status, charClass, now)
    GLF:Emit("GLF_SCHEDULED_RUNS_UPDATED")
    return true
end

function ScheduledRunsManager:Withdraw(eventId, customCharName)
    local run = self:GetRunById(eventId)
    if not run or run.deleted then return false end

    local charName = CanonicalName(customCharName or GLF:GetPlayerShortName())
    if not run.signups or not run.signups[charName] then return false end

    local prevStatus = run.signups[charName].status

    run.signups[charName] = nil
    local now = GetServerTime()
    if not now or now <= 0 then now = time() end
    run.updatedAt = now

    self:BroadcastSignUp(eventId, charName, "DPS", "WITHDRAWN", "WARRIOR", now)
    GLF:Emit("GLF_SCHEDULED_RUNS_UPDATED")

    -- Notify creator if a CONFIRMED member withdrew
    local myName = CanonicalName(GLF:GetPlayerShortName())
    if prevStatus == "CONFIRMED" and CanonicalName(run.creator) ~= myName then
        local sum = self:GetRunRoleSummary(run)
        local standbyNotice = (sum.standby > 0) and string.format(" (%d standby member(s) available)", sum.standby) or ""
        if GLF.UI and GLF.UI.Widgets and GLF.UI.Widgets.ShowNotificationToast then
            GLF.UI.Widgets:ShowNotificationToast("Member Withdrew", string.format("%s withdrew from %s%s", charName, run.dungeon, standbyNotice), "Interface\\Icons\\Spell_ChargeNegative")
        end
    end

    return true
end

function ScheduledRunsManager:PromoteToConfirmed(eventId, charName)
    local run = self:GetRunById(eventId)
    if not run or run.deleted then return false end

    local myName = CanonicalName(GLF:GetPlayerShortName())
    local isCreator = (CanonicalName(run.creator) == myName)
    local isOfficer = GLF:IsPlayerOfficerOrGM()

    if not isCreator and not isOfficer then
        return false, "Only the creator or an Officer can promote signups."
    end

    local cTarget = CanonicalName(charName)
    if not run.signups or not run.signups[cTarget] then return false end

    local now = GetServerTime()
    if not now or now <= 0 then now = time() end

    run.signups[cTarget].status = "CONFIRMED"
    run.signups[cTarget].updatedAt = now
    run.updatedAt = now

    self:BroadcastSignUp(eventId, cTarget, run.signups[cTarget].role, "CONFIRMED", run.signups[cTarget].class, now)
    GLF:Emit("GLF_SCHEDULED_RUNS_UPDATED")
    GLF:Print(string.format("|cff38D975[Promoted]|r Promoted |cffFFD700%s|r to Confirmed for %s.", cTarget, run.dungeon))
    return true
end

-- ============================================================================
-- Group Invite Execution (Staggered 0.15s Safe Invite Queue)
-- ============================================================================
function ScheduledRunsManager:InviteConfirmedMembers(eventId)
    local run = self:GetRunById(eventId)
    if not run or run.deleted then return end

    local myName = CanonicalName(GLF:GetPlayerShortName())
    local toInvite = {}

    for name, s in pairs(run.signups or {}) do
        if s.status == "CONFIRMED" and CanonicalName(name) ~= myName then
            table.insert(toInvite, name)
        end
    end

    if #toInvite == 0 then
        GLF:Print(string.format("No other confirmed members to invite for %s.", run.dungeon))
        return
    end

    GLF:Print(string.format("|cff38D975[Inviting Group]|r Sending party/raid invites to %d confirmed member(s) for %s...", #toInvite, run.dungeon))

    for idx, targetName in ipairs(toInvite) do
        local delay = (idx - 1) * 0.20
        if C_Timer and C_Timer.After then
            C_Timer.After(delay, function()
                if GLF.Compat and GLF.Compat.InviteUnit then
                    GLF.Compat.InviteUnit(targetName)
                elseif InviteUnit then
                    InviteUnit(targetName)
                end
            end)
        else
            if GLF.Compat and GLF.Compat.InviteUnit then
                GLF.Compat.InviteUnit(targetName)
            elseif InviteUnit then
                InviteUnit(targetName)
            end
        end
    end
end

-- ============================================================================
-- Native WoW Calendar Export (C_Calendar 1-Click Hardware Action)
-- ============================================================================
function ScheduledRunsManager:CanExportToWoWCalendar()
    return (C_Calendar ~= nil and (C_Calendar.CreateGuildSignUpEvent ~= nil or C_Calendar.CreateGuildAnnouncementEvent ~= nil))
        or (CalendarNewGuildEvent ~= nil)
end

function ScheduledRunsManager:ExportToNativeCalendar(eventId)
    local run = self:GetRunById(eventId)
    if not run or run.deleted then return false, "Run not found." end

    if not self:CanExportToWoWCalendar() then
        return false, "Native WoW Calendar API is not available on this client."
    end

    local d = date("*t", run.startTime)
    if not d then return false, "Invalid start date." end

    local title = string.format("[%s] %s", (run.category == "PVP" and "PvP" or "Dungeon"), run.dungeon)
    local runIdTag = string.format("[GLF-ID:%s]", run.id)
    local desc = string.format("%s\n\n%s\nOrganized by %s in Guild Ledger: Forever.\nSign up & manage roles in the addon!",
        (run.note and run.note ~= "") and run.note or "Guild Scheduled Run",
        runIdTag,
        run.creator
    )

    -- Ensure calendar data is loaded/open
    if C_Calendar and C_Calendar.OpenCalendar then
        pcall(C_Calendar.OpenCalendar)
    elseif OpenCalendar then
        pcall(OpenCalendar)
    end

    local success, err = pcall(function()
        -- 1. Initialize creation of guild signup event (or announcement fallback)
        if C_Calendar and C_Calendar.CreateGuildSignUpEvent then
            C_Calendar.CreateGuildSignUpEvent()
        elseif C_Calendar and C_Calendar.CreateGuildAnnouncementEvent then
            C_Calendar.CreateGuildAnnouncementEvent()
        elseif CalendarNewGuildEvent then
            CalendarNewGuildEvent()
        end

        local day = d.day or d.monthDay

        -- 2. Set title (Notice: C_Calendar.EventSetTitle, NOT SetTitle!)
        if C_Calendar and C_Calendar.EventSetTitle then
            C_Calendar.EventSetTitle(title)
        elseif CalendarEventSetTitle then
            CalendarEventSetTitle(title)
        end

        -- 3. Set description
        if C_Calendar and C_Calendar.EventSetDescription then
            C_Calendar.EventSetDescription(desc)
        elseif CalendarEventSetDescription then
            CalendarEventSetDescription(desc)
        end

        -- 4. Set date (month, day, year)
        if C_Calendar and C_Calendar.EventSetDate then
            C_Calendar.EventSetDate(d.month, day, d.year)
        elseif CalendarEventSetDate then
            CalendarEventSetDate(d.month, day, d.year)
        end

        -- 5. Set time (hour, min)
        -- In WoW API, EventSetTime takes (hour, minute)
        if C_Calendar and C_Calendar.EventSetTime then
            C_Calendar.EventSetTime(d.hour, d.min)
        elseif CalendarEventSetTime then
            CalendarEventSetTime(d.hour, d.min)
        end

        -- 6. Set event type (1 = Dungeon/Raid)
        if C_Calendar and C_Calendar.EventSetType then
            C_Calendar.EventSetType(1)
        elseif CalendarEventSetType then
            CalendarEventSetType(1)
        end

        -- 7. Submit / Add Event
        if C_Calendar and C_Calendar.AddEvent then
            C_Calendar.AddEvent()
        elseif CalendarAddEvent then
            CalendarAddEvent()
        end

        -- 8. Refresh open CalendarFrame if shown
        if CalendarFrame and CalendarFrame:IsShown() and CalendarFrame_Update then
            CalendarFrame_Update()
        end
    end)

    if success then
        run.calendarExported = true
        GLF:Print(string.format("|cff38D975[WoW Calendar]|r Exported |cffFFD700%s|r to the native guild calendar!", title))
        if GLF.UI and GLF.UI.Widgets and GLF.UI.Widgets.ShowNotificationToast then
            GLF.UI.Widgets:ShowNotificationToast("Calendar Exported", string.format("Added %s to Guild Calendar", run.dungeon), "Interface\\Icons\\INV_Misc_Book_09")
        end
        return true
    else
        return false, string.format("Calendar export failed: %s", tostring(err))
    end
end

function ScheduledRunsManager:RemoveFromNativeCalendar(run)
    if not run or not run.startTime then return false end

    local d = date("*t", run.startTime)
    if not d then return false end

    local day = d.day or d.monthDay
    local curTime = C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime and C_DateAndTime.GetCurrentCalendarTime()
    local monthOffset = 0
    if curTime and curTime.year and curTime.month then
        monthOffset = (d.year - curTime.year) * 12 + (d.month - curTime.month)
    end

    -- Ensure calendar data is loaded
    if C_Calendar and C_Calendar.OpenCalendar then
        pcall(C_Calendar.OpenCalendar)
    end

    local numEvents = 0
    if C_Calendar and C_Calendar.GetNumDayEvents then
        numEvents = C_Calendar.GetNumDayEvents(monthOffset, day) or 0
    elseif CalendarGetNumDayEvents then
        numEvents = CalendarGetNumDayEvents(monthOffset, day) or 0
    end

    if numEvents <= 0 then return false end

    local runIdTag = string.format("[GLF-ID:%s]", run.id)
    local targetTitle = string.format("[%s] %s", (run.category == "PVP" and "PvP" or "Dungeon"), run.dungeon)

    -- Base keyword from dungeon name, e.g. "Stratholme" from "Stratholme (Live / Undead)"
    local dungeonKeyword = string.match(run.dungeon or "", "^([%a%s]+)")
    if dungeonKeyword then
        dungeonKeyword = string.gsub(dungeonKeyword, "^%s*(.-)%s*$", "%1") -- trim
    end

    local foundIndex = nil

    for i = 1, numEvents do
        local isMatch = false
        local eventTitle = nil

        if C_Calendar and C_Calendar.GetDayEvent then
            local info = C_Calendar.GetDayEvent(monthOffset, day, i)
            if info then eventTitle = info.title end
        elseif CalendarGetDayEvent then
            local t = CalendarGetDayEvent(monthOffset, day, i)
            eventTitle = t
        end

        -- Try to open event to inspect description
        local opened = false
        if C_Calendar and C_Calendar.OpenEvent then
            -- Note: WoW C_Calendar.OpenEvent takes (offsetDay, eventIndex, monthOffset)
            opened = pcall(C_Calendar.OpenEvent, day, i, monthOffset)
            if not opened then
                pcall(C_Calendar.OpenEvent, monthOffset, day, i)
            end
        elseif CalendarOpenEvent then
            pcall(CalendarOpenEvent, monthOffset, day, i)
        end

        -- Check description for GLF ID tag
        local eventInfo = nil
        if C_Calendar and C_Calendar.GetEventInfo then
            eventInfo = C_Calendar.GetEventInfo()
        elseif CalendarGetEventInfo then
            local t, dText = CalendarGetEventInfo()
            eventInfo = { title = t, description = dText }
        end

        if eventInfo and eventInfo.description then
            if string.find(eventInfo.description, runIdTag, 1, true) or string.find(eventInfo.description, run.id, 1, true) then
                isMatch = true
            end
        end

        -- Fallback: Check title / dungeon keyword
        if not isMatch and eventTitle then
            if eventTitle == targetTitle then
                isMatch = true
            elseif dungeonKeyword and string.len(dungeonKeyword) >= 4 and string.find(eventTitle, dungeonKeyword, 1, true) then
                isMatch = true
            elseif string.find(targetTitle, eventTitle, 1, true) then
                isMatch = true
            elseif string.find(eventTitle, run.dungeon, 1, true) then
                isMatch = true
            end
        end

        if isMatch then
            foundIndex = i
            break
        end
    end

    if not foundIndex then return false end

    -- Perform removal
    local removed = false

    -- Method 1: ContextMenu (Blizzard native right-click delete)
    if C_Calendar and C_Calendar.ContextMenuSelectEvent and C_Calendar.ContextMenuEventRemove then
        pcall(function()
            C_Calendar.ContextMenuSelectEvent(monthOffset, day, foundIndex)
            C_Calendar.ContextMenuEventRemove()
            removed = true
        end)
    end

    -- Method 2: Direct RemoveEvent on the opened event
    if not removed and C_Calendar and C_Calendar.RemoveEvent then
        pcall(function()
            C_Calendar.RemoveEvent()
            removed = true
        end)
    elseif not removed and CalendarContextEventRemove then
        pcall(function()
            CalendarContextEventRemove()
            removed = true
        end)
    end

    -- Close open event windows and refresh calendar
    pcall(function()
        if CalendarCloseEvent then CalendarCloseEvent() end
        if CalendarViewGuildEventFrame and CalendarViewGuildEventFrame:IsShown() then
            CalendarViewGuildEventFrame:Hide()
        end
        if CalendarCreateEventFrame and CalendarCreateEventFrame:IsShown() then
            CalendarCreateEventFrame:Hide()
        end
        if CalendarFrame and CalendarFrame:IsShown() and CalendarFrame_Update then
            CalendarFrame_Update()
        end
    end)

    return removed
end

-- ============================================================================
-- P2P Wire Protocol (GLF2 SyncEngine Broadcasting & Handlers)
-- ============================================================================
function ScheduledRunsManager:BroadcastRunUpsert(run)
    if not GLF.SyncEngine then return end
    local payload = string.format("%s^%s^%s^%s^%d^%d^%s^%s^%d^%s",
        run.id,
        run.category or "DUNGEON",
        run.activityKey or "RUN",
        run.dungeon or "Guild Run",
        run.startTime or 0,
        run.maxSize or 5,
        run.creator or "",
        string.gsub(run.note or "", "%^", " "),
        run.updatedAt or 0,
        run.deleted and "1" or "0"
    )
    GLF.SyncEngine:QueueMessage("RUN_UPSERT", payload, "GUILD", nil, nil, "GLF2")
end

function ScheduledRunsManager:BroadcastSignUp(eventId, charName, role, status, classFile, updatedAt)
    if not GLF.SyncEngine then return end
    local payload = string.format("%s^%s^%s^%s^%s^%d",
        eventId,
        charName,
        role or "DPS",
        status or "CONFIRMED",
        classFile or "WARRIOR",
        updatedAt or 0
    )
    GLF.SyncEngine:QueueMessage("RUN_SIGNUP", payload, "GUILD", nil, nil, "GLF2")
end

function ScheduledRunsManager:BroadcastRunDelete(eventId, deletedBy, updatedAt)
    if not GLF.SyncEngine then return end
    local payload = string.format("%s^%s^%d", eventId, deletedBy, updatedAt)
    GLF.SyncEngine:QueueMessage("RUN_DELETE", payload, "GUILD", nil, nil, "GLF2")
end

local function SplitPayload(payload, delimiter)
    delimiter = delimiter or "^"
    local parts = {}
    local start = 1
    while true do
        local pos = string.find(payload, delimiter, start, true)
        if not pos then
            table.insert(parts, string.sub(payload, start))
            break
        end
        table.insert(parts, string.sub(payload, start, pos - 1))
        start = pos + 1
    end
    return parts
end

function ScheduledRunsManager:OnSyncRunUpsert(payload, sender)
    if not payload or payload == "" then return end
    local parts = SplitPayload(payload, "^")
    if #parts < 9 then return end

    local id          = parts[1]
    local category    = parts[2]
    local activityKey = parts[3]
    local dungeon     = parts[4]
    local startTime   = tonumber(parts[5]) or 0
    local maxSize     = tonumber(parts[6]) or 5
    local creator     = parts[7]
    local note        = parts[8]
    local updatedAt   = tonumber(parts[9]) or 0
    local deleted     = (parts[10] == "1")

    local store = self:GetRunsStore()
    local existing = store[id]

    -- LWW: only apply if incoming timestamp is strictly greater
    if existing and (existing.updatedAt or 0) >= updatedAt then
        return
    end

    if existing then
        existing.category    = category
        existing.activityKey = activityKey
        existing.dungeon     = dungeon
        existing.startTime   = startTime
        existing.maxSize     = maxSize
        existing.note        = note
        existing.updatedAt   = updatedAt
        existing.deleted     = deleted
    else
        store[id] = {
            id          = id,
            category    = category,
            activityKey = activityKey,
            dungeon     = dungeon,
            startTime   = startTime,
            maxSize     = maxSize,
            creator     = creator,
            note        = note,
            updatedAt   = updatedAt,
            deleted     = deleted,
            signups     = {},
        }
    end

    GLF:Emit("GLF_SCHEDULED_RUNS_UPDATED")
end

function ScheduledRunsManager:OnSyncSignUp(payload, sender)
    if not payload or payload == "" then return end
    local parts = SplitPayload(payload, "^")
    if #parts < 6 then return end

    local eventId   = parts[1]
    local charName  = CanonicalName(parts[2])
    local role      = parts[3]
    local status    = parts[4]
    local classFile = parts[5]
    local updatedAt = tonumber(parts[6]) or 0

    local store = self:GetRunsStore()
    local run = store[eventId]
    if not run then return end

    run.signups = run.signups or {}
    local existing = run.signups[charName]

    if existing and (existing.updatedAt or 0) >= updatedAt then
        return
    end

    if status == "WITHDRAWN" then
        run.signups[charName] = nil
    else
        run.signups[charName] = {
            role = role,
            status = status,
            class = classFile,
            updatedAt = updatedAt,
        }
    end

    if updatedAt > (run.updatedAt or 0) then
        run.updatedAt = updatedAt
    end

    GLF:Emit("GLF_SCHEDULED_RUNS_UPDATED")
end

function ScheduledRunsManager:OnSyncDelete(payload, sender)
    if not payload or payload == "" then return end
    local parts = SplitPayload(payload, "^")
    if #parts < 3 then return end

    local eventId   = parts[1]
    local deletedBy = parts[2]
    local updatedAt = tonumber(parts[3]) or 0

    local store = self:GetRunsStore()
    local run = store[eventId]
    if not run then return end

    -- Verify authority: sender must be creator or Officer/GM
    local cleanSender = CanonicalName(sender)
    local isCreator = (cleanSender == CanonicalName(run.creator))
    local isOfficer = GLF:IsNameOfficerOrGM(cleanSender)

    if not isCreator and not isOfficer then
        return -- reject unauthorized deletion
    end

    if (run.updatedAt or 0) >= updatedAt then
        return
    end

    run.deleted = true
    run.updatedAt = updatedAt

    GLF:Emit("GLF_SCHEDULED_RUNS_UPDATED")
end

-- ============================================================================
-- 15-Minute Upcoming Run Alert Watcher
-- ============================================================================
local alertedRunIds = {}
ScheduledRunsManager.alertTicker = nil

function ScheduledRunsManager:Check15MinAlerts()
    local store = self:GetRunsStore()
    local now = GetServerTime()
    if not now or now <= 0 then now = time() end
    local myName = CanonicalName(GLF:GetPlayerShortName())

    for id, run in pairs(store) do
        if not run.deleted and not alertedRunIds[id] then
            local diff = (run.startTime or 0) - now
            -- Within 15 minutes (between 60s and 900s)
            if diff > 0 and diff <= 900 then
                local mySignup = run.signups and run.signups[myName]
                if mySignup and (mySignup.status == "CONFIRMED" or mySignup.status == "STANDBY") then
                    alertedRunIds[id] = true
                    local mins = math.max(1, math.floor(diff / 60))
                    local alertMsg = string.format("Your scheduled run for %s starts in %d minute(s)!", run.dungeon, mins)
                    GLF:Print(string.format("|cffFFD700[Upcoming Run Alert]|r %s", alertMsg))
                    if GLF.UI and GLF.UI.Widgets and GLF.UI.Widgets.ShowNotificationToast then
                        GLF.UI.Widgets:ShowNotificationToast("Upcoming Run in 15m", alertMsg, "Interface\\Icons\\INV_Misc_PocketWatch_01", 8959)
                    end
                end
            end
        end
    end
end

-- Hook game events for Auto-Prune & 1-minute ticker
GLF:RegisterGameEvent("PLAYER_ENTERING_WORLD", function()
    C_Timer.After(5, function()
        ScheduledRunsManager:AutoPrune()
    end)
    -- Periodic 60s alert check ticker (ensure only 1 active ticker across zoning/loading screens)
    if ScheduledRunsManager.alertTicker and ScheduledRunsManager.alertTicker.Cancel then
        ScheduledRunsManager.alertTicker:Cancel()
        ScheduledRunsManager.alertTicker = nil
    end
    if C_Timer and C_Timer.NewTicker then
        ScheduledRunsManager.alertTicker = C_Timer.NewTicker(60, function()
            ScheduledRunsManager:Check15MinAlerts()
        end)
    end
end)
