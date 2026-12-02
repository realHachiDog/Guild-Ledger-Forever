-- ============================================================================
-- Guild Ledger: Forever - Modules/Treasury/DonateManager.lua
-- Officer/GM Donation Goal Postings & Real-Time Contributor Leaderboards
-- ============================================================================

local _, GLF = ...

local DonateManager = {}
GLF:RegisterModule("DonateManager", DonateManager)

function DonateManager:SetActiveCampaign(title, description, goalGold, resetProgressToNow)
    if not GLF:IsPlayerOfficerOrGM() then
        GLF:Print("Only Officers and the Guild Master can publish or edit a Donation Campaign.")
        return false
    end

    local gdb = GLF:GetGuildDB()
    local now = GetServerTime()
    local oldCamp = gdb.treasury.activeCampaign
    local oldTitle = oldCamp and oldCamp.title or ""
    local newTitle = (title and title ~= "") and title or "Guild Treasury Goal"

    -- If title changed, or explicitly requested, or previous start was missing/0, start fresh:
    local isDifferentGoal = (oldTitle ~= "" and oldTitle ~= newTitle)
    local shouldReset = resetProgressToNow or isDifferentGoal or (not oldCamp) or (not oldCamp.startTimestamp) or (oldCamp.startTimestamp <= 0)
    local startTimestamp = shouldReset and now or oldCamp.startTimestamp

    gdb.treasury.activeCampaign = {
        id = "camp_" .. tostring(now),
        title = newTitle,
        description = (description and description ~= "") and description or "Support our guild's progression by depositing gold into the Guild Bank!",
        goalCopper = math.max(10000, (tonumber(goalGold) or 100) * 10000),
        startTimestamp = startTimestamp,
        createdBy = GLF:GetPlayerShortName(),
        creatorGUID = UnitGUID("player") or "",
        updatedAt = now,
        isActive = true,
    }

    GLF.Database:TouchSyncState("CAMPAIGN", GLF:GetPlayerShortName())
    self:BroadcastCampaign()
    GLF:Emit("GLF_CAMPAIGN_UPDATED")
    GLF:Print("Published new Guild Donation Goal: |cffFFD700" .. gdb.treasury.activeCampaign.title .. "|r")
    return true
end

function DonateManager:BroadcastCampaign(channel, target)
    if not GLF.SyncEngine then return end
    local gdb = GLF:GetGuildDB()
    local c = gdb.treasury.activeCampaign
    if not c or not c.isActive or (c.updatedAt or 0) <= 0 or (c.goalCopper or 0) <= 0 then return end

    local payload = GLF.SyncEngine:EncodeMap({
        id = c.id,
        title = c.title,
        description = c.description,
        goalCopper = c.goalCopper,
        startTimestamp = c.startTimestamp,
        createdBy = c.createdBy,
        creatorGUID = c.creatorGUID or "",
        updatedAt = c.updatedAt,
        isActive = c.isActive and true or false,
    })
    GLF.SyncEngine:QueueMessage("CAMP", payload, channel, target)
end

function DonateManager:OnSyncCampaign(data, sender)
    if not data or not data.updatedAt then return end

    local creator = data.createdBy or sender

    -- Authenticated sender verification via RBAC Policy (defaults to Officer/GM when policy.rev == 0).
    -- Unauthenticated text payloads (like creatorGUID) are strictly rejected to prevent privilege spoofing.
    local isAuthorized = (GLF.HasPermission and GLF:HasPermission(sender, "CAMP_SET")) or GLF:IsNameOfficerOrGM(sender)
    if GLF.PolicyManager then
        local pol = GLF.PolicyManager:GetPolicy()
        if pol and (tonumber(pol.rev) or 0) > 0 then
            isAuthorized = GLF:HasPermission(sender, "CAMP_SET")
        end
    end
    if not isAuthorized and GLF:IsSamePlayer(sender, GLF:GetPlayerShortName()) and GLF:IsMasterDeveloper() then
        isAuthorized = true
    end

    if not isAuthorized then
        GLF:Debug("Rejected donation campaign from unauthorized member: " .. tostring(sender))
        return
    end

    local gdb = GLF:GetGuildDB()
    local currentRev = gdb.treasury.activeCampaign and gdb.treasury.activeCampaign.updatedAt or 0

    if tonumber(data.updatedAt) > currentRev then
        local startTs = tonumber(data.startTimestamp) or 0
        if startTs <= 0 then
            startTs = tonumber(data.updatedAt) or GetServerTime()
        end
        gdb.treasury.activeCampaign = {
            id = data.id or "camp_sync",
            title = data.title or "Guild Goal",
            description = data.description or "",
            goalCopper = tonumber(data.goalCopper) or 0,
            startTimestamp = startTs,
            createdBy = creator,
            creatorGUID = creatorGUID or "",
            updatedAt = tonumber(data.updatedAt),
            isActive = data.isActive ~= false,
        }
        GLF.Database:TouchSyncState("CAMPAIGN", sender)
        GLF:Emit("GLF_CAMPAIGN_UPDATED")
    end
end

function DonateManager:GetLeaderboardAndSummary(filterMode)
    filterMode = filterMode or "CAMPAIGN"
    local gdb = GLF:GetGuildDB()
    local camp = gdb.treasury.activeCampaign
    local now = GetServerTime()

    -- Auto-heal camp.startTimestamp if it was 0 or missing
    if camp and (not camp.startTimestamp or camp.startTimestamp <= 0) then
        camp.startTimestamp = (camp.updatedAt and camp.updatedAt > 0) and camp.updatedAt or now
    end

    local cutoffTime = 0
    if filterMode == "CAMPAIGN" and camp then
        cutoffTime = (camp.startTimestamp and camp.startTimestamp > 0) and camp.startTimestamp or (camp.updatedAt or 0)
    elseif filterMode == "WEEKLY" then
        cutoffTime = now - (7 * 86400)
    end

    local byPlayer = {}
    local totalCampaignDeposits = 0
    local totalCampaignWithdrawals = 0
    local totalAllTimeDeposits = 0
    local totalAllTimeWithdrawals = 0
    local recentTransactions = {}

    for _, tx in pairs(gdb.treasury.transactions) do
        table.insert(recentTransactions, tx)
        local amt = tonumber(tx.amount) or 0
        local ts = tonumber(tx.timestamp) or 0

        if tx.type == "deposit" then
            totalAllTimeDeposits = totalAllTimeDeposits + amt
            if ts >= (camp and camp.startTimestamp or 0) then
                totalCampaignDeposits = totalCampaignDeposits + amt
            end

            if ts >= cutoffTime then
                local rawChar = GLF:ShortName(tx.player or "Unknown")
                local mainChar = (GLF.GetMainForCharacter and GLF:GetMainForCharacter(rawChar)) or rawChar
                if not byPlayer[mainChar] then
                    byPlayer[mainChar] = {
                        player = mainChar,
                        totalDonated = 0,
                        depositCount = 0,
                        lastDepositAt = 0,
                        altBreakdown = {},
                        contributorCharsCount = 0,
                    }
                end
                local entry = byPlayer[mainChar]
                entry.totalDonated = entry.totalDonated + amt
                entry.depositCount = entry.depositCount + 1
                if not entry.altBreakdown[rawChar] then
                    entry.altBreakdown[rawChar] = 0
                    entry.contributorCharsCount = entry.contributorCharsCount + 1
                end
                entry.altBreakdown[rawChar] = entry.altBreakdown[rawChar] + amt
                if ts > entry.lastDepositAt then
                    entry.lastDepositAt = ts
                end
            end
        elseif tx.type == "withdraw" or tx.type == "repair" then
            totalAllTimeWithdrawals = totalAllTimeWithdrawals + amt
            if ts >= (camp and camp.startTimestamp or 0) then
                totalCampaignWithdrawals = totalCampaignWithdrawals + amt
            end
        end
    end

    local rosterMap = GLF:GetAllGuildRosterMap()
    local leaderboard = {}
    for player, entry in pairs(byPlayer) do
        local rInfo = rosterMap[player]
        entry.class = rInfo and rInfo.class or "PRIEST"
        entry.rankName = rInfo and rInfo.rankName or "Member"
        table.insert(leaderboard, entry)
    end

    table.sort(leaderboard, function(a, b)
        if a.totalDonated == b.totalDonated then
            return a.lastDepositAt > b.lastDepositAt
        end
        return a.totalDonated > b.totalDonated
    end)

    for idx, row in ipairs(leaderboard) do
        row.rank = idx
    end

    table.sort(recentTransactions, function(a, b)
        return (a.timestamp or 0) > (b.timestamp or 0)
    end)

    local liveBankBal = tonumber(gdb.treasury.bankBalanceCopper) or 0
    local netCampaign = math.max(0, totalCampaignDeposits - totalCampaignWithdrawals)
    -- Authoritative: prioritize live bank balance whenever available (> 0), falling back to net campaign transactions
    local effectiveCollected = (liveBankBal > 0) and liveBankBal or netCampaign

    local hasActiveGoal = (camp and camp.isActive and (camp.goalCopper or 0) > 0 and (camp.updatedAt or 0) > 0)
    local goalCopper = hasActiveGoal and camp.goalCopper or 0
    local remainingCopper = hasActiveGoal and math.max(0, goalCopper - effectiveCollected) or 0
    local percent = (hasActiveGoal and goalCopper > 0) and math.min(100, (effectiveCollected / goalCopper) * 100) or 0

    return {
        hasActiveGoal = hasActiveGoal,
        campaign = camp,
        collectedCopper = effectiveCollected,
        goalCopper = goalCopper,
        remainingCopper = remainingCopper,
        progressPercent = percent,
        totalAllTimeDeposits = totalAllTimeDeposits,
        totalAllTimeWithdrawals = totalAllTimeWithdrawals,
        leaderboard = leaderboard,
        recentTransactions = recentTransactions,
    }
end

function DonateManager:Init()
end
