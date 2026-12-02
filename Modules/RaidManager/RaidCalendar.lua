-- ============================================================================
-- Guild Ledger: Forever - Modules/RaidManager/RaidCalendar.lua
-- Officer/GM Raid Event Publisher & Role Sign-Up System with Lockout Warnings
-- ============================================================================

local _, GLF = ...

local RaidCalendar = {}
GLF:RegisterModule("RaidCalendar", RaidCalendar)

-- Officer / GM creates a new scheduled guild raid
function RaidCalendar:CreateRaidEvent(raidKey, title, dateTimeStr, note)
    if not GLF:IsPlayerOfficerOrGM() then
        GLF:Print("Only Officers and the Guild Master can post official Guild Raid events.")
        return nil
    end

    local gdb = GLF:GetGuildDB()
    local now = GetServerTime()
    local raidMeta = (GLF.Data.RaidByKey and GLF.Data.RaidByKey[raidKey]) or (GLF.Data.Raids and GLF.Data.Raids[1]) or {
        key = "BARROW_DEEPS", name = "Barrow Deeps", size = 10
    }
    local creator = GLF:GetPlayerShortName()

    local eventId = "raid_" .. GLF:HashString(raidMeta.key .. tostring(now) .. creator)
    local ev = {
        id = eventId,
        raidKey = raidMeta.key,
        instanceName = raidMeta.name,
        size = raidMeta.size,
        title = (title and title ~= "") and title or (raidMeta.name .. " Guild Progression"),
        dateTimeStr = (dateTimeStr and dateTimeStr ~= "") and dateTimeStr or "Wednesday 20:00 ST",
        note = note or "Bring flasks, food buffs, and be on Discord 15m before pull!",
        createdBy = creator,
        updatedAt = now,
        signups = {},
    }

    gdb.raids.events[eventId] = ev
    GLF.Database:TouchSyncState("RAIDS", creator)
    self:BroadcastRaidEvent(ev)
    GLF:Emit("GLF_RAIDS_UPDATED")
    GLF:Print("Scheduled Guild Raid: |cffE5B842" .. ev.title .. "|r (" .. ev.dateTimeStr .. ")")
    return ev
end

function RaidCalendar:DeleteRaidEvent(eventId)
    if not GLF:IsPlayerOfficerOrGM() then
        GLF:Print("Only Officers and the Guild Master can delete Guild Raid events.")
        return
    end
    local gdb = GLF:GetGuildDB()
    if gdb.raids.events[eventId] then
        gdb.raids.events[eventId] = nil
        if GLF.SyncEngine then
            GLF.SyncEngine:QueueMessage("RAID_EV", GLF.SyncEngine:EncodeMap({
                id = eventId,
                remove = true,
                by = GLF:GetPlayerShortName(),
                updatedAt = GetServerTime(),
            }))
        end
        GLF.Database:TouchSyncState("RAIDS", GLF:GetPlayerShortName())
        GLF:Emit("GLF_RAIDS_UPDATED")
    end
end

-- Any Guild Member signs up for a scheduled Raid Event with Role & Status
function RaidCalendar:SignUpForRaid(eventId, role, status, note)
    local gdb = GLF:GetGuildDB()
    local ev = gdb.raids.events[eventId]
    if not ev then return false end

    local myName = GLF:GetPlayerShortName()
    local _, myClass = UnitClass("player")
    local myIlvl = GLF:GetPlayerEquippedItemLevel()
    local now = GetServerTime()

    local lockRec = gdb.raids.memberLockouts[myName]
    local isLocked = false
    if lockRec and lockRec.instances and lockRec.instances[ev.raidKey] then
        local inst = lockRec.instances[ev.raidKey]
        if (inst.resetAt or 0) > now and (inst.progress or 0) > 0 then
            isLocked = true
        end
    end

    local signup = {
        player = myName,
        class = myClass or "WARRIOR",
        ilvl = myIlvl,
        role = role or "MELEE",
        status = status or "CONFIRMED",
        note = note or "",
        hasLockoutWarning = isLocked,
        timestamp = now,
    }

    ev.signups[myName] = signup
    if GLF.SyncEngine then
        local payload = GLF.SyncEngine:EncodeMap({
            eventId = eventId,
            player = myName,
            class = signup.class,
            ilvl = myIlvl,
            role = signup.role,
            status = signup.status,
            note = signup.note,
            warn = isLocked,
            timestamp = now,
        })
        GLF.SyncEngine:QueueMessage("RAID_SIGN", payload)
    end

    GLF:Emit("GLF_RAIDS_UPDATED")
    GLF:Print(string.format("Signed up for |cffFFD700%s|r as |cff66CCFF%s|r (%s, %s).", ev.title, role or "DPS", GLF:FormatItemLevelBadge(myIlvl), status or "CONFIRMED"))
    return true
end

function RaidCalendar:BroadcastRaidEvent(ev, channel, target)
    if not GLF.SyncEngine then return end
    local payload = GLF.SyncEngine:EncodeMap({
        id = ev.id,
        raidKey = ev.raidKey,
        title = ev.title,
        dateTimeStr = ev.dateTimeStr,
        note = ev.note,
        createdBy = ev.createdBy,
        updatedAt = ev.updatedAt,
    })
    GLF.SyncEngine:QueueMessage("RAID_EV", payload, channel, target)
end

function RaidCalendar:OnSyncMessage(msgType, data, sender)
    local gdb = GLF:GetGuildDB()
    if msgType == "RAID_EV" then
        if not data.id then return end
        -- Raid events can only be created / deleted by Officers & the Guild Master
        local author = data.remove and (data.by or sender) or (data.createdBy or sender)
        if not GLF:IsNameOfficerOrGM(author) and not GLF:IsNameOfficerOrGM(sender) then
            GLF:Debug("Rejected raid event packet from non-officer: " .. tostring(author))
            return
        end
        local existing = gdb.raids.events[data.id]
        local incomingUpdatedAt = tonumber(data.updatedAt) or 0

        -- LWW: Prevent stale packets from overwriting newer raid events or removals
        if existing and incomingUpdatedAt > 0 and (existing.updatedAt or 0) > incomingUpdatedAt then
            return -- Stale update rejected
        end

        if data.remove then
            gdb.raids.events[data.id] = nil
        else
            local rKey = data.raidKey or "BARROW_DEEPS"
            local defaultName = "Barrow Deeps"
            local defaultSize = 10
            if GLF.Data and GLF.Data.Raids then
                for _, r in ipairs(GLF.Data.Raids) do
                    if r.key == rKey then
                        defaultName = r.name
                        defaultSize = r.size
                        break
                    end
                end
            end
            gdb.raids.events[data.id] = {
                id = data.id,
                raidKey = rKey,
                instanceName = (data.instanceName and data.instanceName ~= "") and data.instanceName or defaultName,
                size = tonumber(data.size) or defaultSize,
                title = data.title or "Guild Raid",
                dateTimeStr = data.dateTimeStr or "Upcoming",
                note = data.note or "",
                createdBy = data.createdBy or sender,
                updatedAt = incomingUpdatedAt > 0 and incomingUpdatedAt or GetServerTime(),
                signups = existing and existing.signups or {},
            }
        end
        GLF:Emit("GLF_RAIDS_UPDATED")
    elseif msgType == "RAID_SIGN" then
        local ev = data.eventId and gdb.raids.events[data.eventId]
        if ev then
            local p = data.player or sender
            ev.signups[p] = {
                player = p,
                class = data.class or "WARRIOR",
                ilvl = tonumber(data.ilvl) or 0,
                role = data.role or "MELEE",
                status = data.status or "CONFIRMED",
                note = data.note or "",
                hasLockoutWarning = data.warn and true or false,
                timestamp = tonumber(data.timestamp) or GetServerTime(),
            }
            GLF:Emit("GLF_RAIDS_UPDATED")
        end
    end
end

function RaidCalendar:GetRaidEvents()
    local gdb = GLF:GetGuildDB()
    local list = {}
    for _, ev in pairs(gdb.raids.events) do
        table.insert(list, ev)
    end
    table.sort(list, function(a, b) return (a.updatedAt or 0) > (b.updatedAt or 0) end)
    return list
end

function RaidCalendar:Init()
end
