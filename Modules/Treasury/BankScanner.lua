-- ============================================================================
-- Guild Ledger: Forever - Modules/Treasury/BankScanner.lua
-- Passive Guild Bank Money Log Reader + Instant Deposit/Withdraw Hooks
-- Uses Rolling-Window Sequence Deduplication + Direct Hook Fingerprinting
-- ============================================================================

local _, GLF = ...

local BankScanner = {}
GLF:RegisterModule("BankScanner", BankScanner)

-- Computes a signature string for a native Guild Bank money log entry
local function MakeEntrySignature(transType, playerName, amountCopper)
    return string.format("%s:%s:%d", tostring(transType), GLF:ShortName(playerName), tonumber(amountCopper) or 0)
end

-- Counts how many matching transactions (same type, canonical player name, and exact copper amount)
-- exist in gdb.treasury.transactions within windowSeconds of approxTimestamp
function BankScanner:CountMatchingTransactionsInDB(transType, playerName, amountCopper, approxTimestamp, windowSeconds)
    local gdb = GLF:GetGuildDB()
    windowSeconds = windowSeconds or 172800 -- 48 hours tolerance for native bank log's coarse day/hour estimates
    local shortPlayer = GLF:ShortName(playerName)
    local amt = tonumber(amountCopper) or 0
    local count = 0

    for _, tx in pairs(gdb.treasury.transactions) do
        local txPlayer = GLF:ShortName(tx.player)
        if tx.type == transType and txPlayer == shortPlayer and tonumber(tx.amount) == amt then
            local diff = math.abs((tonumber(tx.timestamp) or 0) - approxTimestamp)
            if diff <= windowSeconds then
                count = count + 1
            end
        end
    end
    return count
end

-- Returns an ordered list of matching non-manual transactions in the DB for reconciliation
function BankScanner:GetMatchingBankTransactionsInDB(transType, playerName, amountCopper, minTimestamp)
    local gdb = GLF:GetGuildDB()
    local shortPlayer = GLF:ShortName(playerName)
    local amt = tonumber(amountCopper) or 0
    local matches = {}

    for _, tx in pairs(gdb.treasury.transactions) do
        if not tx.isManual and tx.type == transType and tonumber(tx.amount) == amt then
            if GLF:IsSamePlayer(tx.player, shortPlayer) then
                local ts = tonumber(tx.timestamp) or 0
                if not minTimestamp or ts >= minTimestamp then
                    table.insert(matches, tx)
                end
            end
        end
    end

    table.sort(matches, function(a, b)
        return (tonumber(a.timestamp) or 0) < (tonumber(b.timestamp) or 0)
    end)
    return matches
end

-- Reads the live Guild Bank gold balance via GetGuildBankMoney() when the bank is open
function BankScanner:ScanGuildBankBalance()
    if not GetGuildBankMoney then return end
    local isBankOpen = (_G.GuildBankFrame and _G.GuildBankFrame:IsShown()) or self.isBankInteractionOpen
    local ok, money = pcall(GetGuildBankMoney)
    if not ok or type(money) ~= "number" then return end
    if money <= 0 and not isBankOpen then return end

    local gdb = GLF:GetGuildDB()
    local prev = gdb.treasury.bankBalanceCopper
    gdb.treasury.bankBalanceCopper = money
    gdb.treasury.bankBalanceUpdatedAt = GetServerTime()

    if prev ~= money then
        GLF:Emit("GLF_LEDGER_UPDATED")
    end
end

-- Finds the longest overlap between the end of `oldSeq` and the start of `newSeq`
local function FindNewTransactionsStartIndex(oldSeq, newSeq)
    if not oldSeq or #oldSeq == 0 then
        return 1
    end
    local nOld = #oldSeq
    local nNew = #newSeq

    for L = math.min(nOld, nNew), 1, -1 do
        local match = true
        for k = 1, L do
            if oldSeq[nOld - L + k] ~= newSeq[k] then
                match = false
                break
            end
        end
        if match then
            return L + 1
        end
    end

    return 1
end

-- ============================================================================
-- Instant Direct Hook Recording (When an addon user deposits/withdraws gold)
-- ============================================================================
function BankScanner:OnDirectPlayerMoneyAction(transType, copperAmount)
    copperAmount = tonumber(copperAmount) or 0
    if copperAmount <= 0 then return end

    local gdb = GLF:GetGuildDB()
    local now = GetServerTime()
    local myName = GLF:GetPlayerShortName()
    local sig = MakeEntrySignature(transType, myName, copperAmount)
    local twoHourBucket = math.floor(now / 7200)

    self.lastDirectActionSig = sig
    self.lastDirectActionTime = now

    -- Append to lastBankSequence so when the native bank log refreshes 1 second later,
    -- the rolling-window matcher already recognizes this transaction!
    gdb.treasury.lastBankSequence = gdb.treasury.lastBankSequence or {}
    table.insert(gdb.treasury.lastBankSequence, sig)
    if #gdb.treasury.lastBankSequence > 30 then
        table.remove(gdb.treasury.lastBankSequence, 1)
    end

    -- Count occurrences of this exact signature in the current 2-hour bucket
    local sameBucketCount = 1
    for _, tx in pairs(gdb.treasury.transactions) do
        if tx.type == transType and tx.player == myName and tonumber(tx.amount) == copperAmount then
            if math.floor((tonumber(tx.timestamp) or 0) / 7200) == twoHourBucket then
                sameBucketCount = sameBucketCount + 1
            end
        end
    end

    local txId = "tx_" .. GLF:HashString(string.format("%s|%d|%d", sig, twoHourBucket, sameBucketCount))
    if not gdb.treasury.transactions[txId] then
        local txRecord = {
            id = txId,
            type = transType,
            player = myName,
            amount = copperAmount,
            timestamp = now,
            recordedBy = myName,
        }
        gdb.treasury.transactions[txId] = txRecord
        self:PruneOldTransactions()
        GLF.Database:TouchSyncState("TREASURY", myName)
        self:BroadcastTransaction(txRecord)
        GLF:Emit("GLF_LEDGER_UPDATED")

        if transType == "deposit" then
            GLF:Print(string.format("Recorded & synced your Guild Bank deposit of %s!", GLF:FormatMoney(copperAmount)))
        end
    end
end

-- ============================================================================
-- Passive Native Guild Bank Money Log Scanner (Captures ALL members, including those without the addon)
-- ============================================================================
function BankScanner:ScanGuildBankMoneyLog()
    self:ScanGuildBankBalance()

    if not GetNumGuildBankMoneyTransactions or not GetGuildBankMoneyTransaction then
        return
    end

    local numTx = GetNumGuildBankMoneyTransactions() or 0
    if numTx <= 0 then return end

    local gdb = GLF:GetGuildDB()
    local now = GetServerTime()
    local recorder = GLF:GetPlayerShortName()

    local rawEntries = {}
    local currentSeq = {}

    for i = 1, numTx do
        local transType, name, amount, years, months, days, hours = GetGuildBankMoneyTransaction(i)
        if transType and name and amount and amount > 0 then
            local shortPlayer = GLF:ShortName(name)
            local sig = MakeEntrySignature(transType, shortPlayer, amount)
            table.insert(currentSeq, sig)

            local elapsedHours = ((years or 0) * 8760) + ((months or 0) * 720) + ((days or 0) * 24) + (hours or 0)
            local approxTimestamp = now - (elapsedHours * 3600)
            local twoHourBucket = math.floor(approxTimestamp / 7200)

            table.insert(rawEntries, {
                index = i,
                type = transType,
                player = shortPlayer,
                amount = amount,
                timestamp = approxTimestamp,
                bucket = twoHourBucket,
                sig = sig,
            })
        end
    end

    if #rawEntries == 0 then return end

    gdb.treasury.lastBankSequence = currentSeq

    local addedCount = 0
    local prunedCount = 0
    local logOccurrences = {}
    local earliestTimestamp = now

    for i = 1, #rawEntries do
        local entry = rawEntries[i]
        logOccurrences[entry.sig] = (logOccurrences[entry.sig] or 0) + 1
        if entry.timestamp < earliestTimestamp then
            earliestTimestamp = entry.timestamp
        end
    end

    -- Horizon: 48 hours earlier than the oldest entry visible in the Blizzard money log
    local horizonTime = earliestTimestamp - 172800

    -- Two-Way Reconciliation against the native Blizzard Money Log (Ground Truth)
    -- 1. Prune phantom multi-peer duplicates if DB has more occurrences of (type, player, amount) than the bank log
    local handledSigs = {}
    for i = 1, #rawEntries do
        local entry = rawEntries[i]
        local sig = entry.sig
        if not handledSigs[sig] then
            handledSigs[sig] = true
            local expectedCount = logOccurrences[sig] or 0
            local dbMatches = self:GetMatchingBankTransactionsInDB(entry.type, entry.player, entry.amount, horizonTime)

            if #dbMatches > expectedCount then
                -- Surplus detected! Keep the earliest expectedCount transactions, delete the phantom surplus duplicates
                for k = expectedCount + 1, #dbMatches do
                    local dupTx = dbMatches[k]
                    if dupTx and dupTx.id and gdb.treasury.transactions[dupTx.id] then
                        gdb.treasury.transactions[dupTx.id] = nil
                        prunedCount = prunedCount + 1
                    end
                end
            end
        end
    end

    -- 2. Insert any missing occurrences into DB and broadcast to peers
    local occurenceCountInScan = {}
    for i = 1, #rawEntries do
        local entry = rawEntries[i]
        occurenceCountInScan[entry.sig] = (occurenceCountInScan[entry.sig] or 0) + 1

        local existingMatches = self:GetMatchingBankTransactionsInDB(entry.type, entry.player, entry.amount, horizonTime)
        if occurenceCountInScan[entry.sig] > #existingMatches then
            local dayBucket = math.floor(entry.timestamp / 86400)
            local txId = "tx_" .. GLF:HashString(string.format("%s|%d|%d", entry.sig, dayBucket, occurenceCountInScan[entry.sig]))
            if gdb.treasury.transactions[txId] then
                txId = txId .. "_" .. tostring(i)
            end
            local txRecord = {
                id = txId,
                type = entry.type,
                player = entry.player,
                amount = entry.amount,
                timestamp = entry.timestamp,
                recordedBy = recorder,
            }
            gdb.treasury.transactions[txId] = txRecord
            addedCount = addedCount + 1

            self:BroadcastTransaction(txRecord)
        end
    end

    if prunedCount > 0 or addedCount > 0 then
        self:PruneOldTransactions()
        GLF.Database:TouchSyncState("TREASURY", recorder)
        GLF:Emit("GLF_LEDGER_UPDATED")
        GLF:Debug(string.format("Scanned Guild Bank: %d added, %d phantom duplicates reconciled.", addedCount, prunedCount))
    end
end

-- Allows Officers/GM to manually log a donation (e.g. sent via Mail or direct Trade)
function BankScanner:AddManualAdjustment(playerName, amountCopper, note, txType)
    if not GLF:IsPlayerOfficerOrGM() then
        GLF:Print("Only Officers and the Guild Master can record manual ledger adjustments.")
        return false
    end

    local gdb = GLF:GetGuildDB()
    local now = GetServerTime()
    local officer = GLF:GetPlayerShortName()
    local shortPlayer = GLF:ShortName(playerName)
    txType = txType or "deposit"

    local txId = "tx_man_" .. GLF:HashString(string.format("%s|%d|%d|%s", shortPlayer, amountCopper, now, officer))
    local txRecord = {
        id = txId,
        type = txType,
        player = shortPlayer,
        amount = tonumber(amountCopper) or 0,
        timestamp = now,
        recordedBy = officer,
        note = note or "Manual Officer Entry",
        isManual = true,
    }

    gdb.treasury.transactions[txId] = txRecord
    GLF.Database:TouchSyncState("TREASURY", officer)
    self:BroadcastTransaction(txRecord)
    GLF:Emit("GLF_LEDGER_UPDATED")
    return true
end

function BankScanner:BroadcastTransaction(tx, channel, target)
    if not GLF.SyncEngine or not tx then return end
    local payload = GLF.SyncEngine:EncodeMap({
        id = tx.id,
        type = tx.type or "deposit",
        player = tx.player,
        amount = tx.amount,
        timestamp = tx.timestamp,
        recordedBy = tx.recordedBy or "Unknown",
        note = tx.note or "",
        isManual = tx.isManual and true or false,
    })
    GLF.SyncEngine:QueueMessage("TX", payload, channel, target)
end

-- Broadcasts recent transactions in compact batches (6 transactions per packet)
-- Supports Catch-Up sync (sends top 50 transactions without time-window restriction)
function BankScanner:BroadcastRecentTransactions(sinceTimestamp, channel, target, isCatchUp)
    if not GLF.SyncEngine then return end
    channel = channel or "WHISPER"
    sinceTimestamp = tonumber(sinceTimestamp) or 0
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.treasury or not gdb.treasury.transactions then return end

    local list = {}
    for _, tx in pairs(gdb.treasury.transactions) do
        if isCatchUp or sinceTimestamp <= 0 or (tx.timestamp or 0) >= (sinceTimestamp - 7200) then
            table.insert(list, tx)
        end
    end

    -- Fallback: if time-window yielded 0 items but we have transactions, send recent ones anyway
    if #list == 0 and sinceTimestamp > 0 then
        for _, tx in pairs(gdb.treasury.transactions) do
            table.insert(list, tx)
        end
    end

    table.sort(list, function(a, b) return (a.timestamp or 0) > (b.timestamp or 0) end)

    local maxLimit = isCatchUp and 50 or 25
    local total = math.min(maxLimit, #list)
    if total == 0 then return end

    local batch = {}
    for i = 1, total do
        local tx = list[i]
        local safeNote = string.gsub(tx.note or "", "[;^~|]", " ")
        local safeRec = string.gsub(tx.recordedBy or "Unknown", "[;^~|]", " ")
        local str = string.format("%s^%s^%s^%d^%d^%s^%d^%s",
            tx.id, tx.type or "deposit", tx.player or "Unknown",
            tonumber(tx.amount) or 0, tonumber(tx.timestamp) or 0,
            safeRec, tx.isManual and 1 or 0, safeNote)
        table.insert(batch, str)

        if #batch >= 6 or i == total then
            local payload = GLF.SyncEngine:EncodeMap({
                b = table.concat(batch, ";"),
            })
            GLF.SyncEngine:QueueMessage("TX", payload, channel, target)
            batch = {}
        end
    end
end

function BankScanner:RequestRecentTransactions(target)
    if not GLF.SyncEngine or not target or target == "" then return end
    if GLF:ShouldDropLegacyPackets() and GLF:IsLegacyClient(target) then return end
    local now = GetTime()
    self.lastTxReqTimes = self.lastTxReqTimes or {}
    if self.lastTxReqTimes[target] and (now - self.lastTxReqTimes[target]) < 15 then
        return
    end
    self.lastTxReqTimes[target] = now
    local gdb = GLF:GetGuildDB()
    local payload = GLF.SyncEngine:EncodeMap({
        ourCount = (gdb and gdb.syncState and gdb.syncState.ledgerCount) or 0,
        ourTime = (gdb and gdb.syncState and gdb.syncState.lastLedgerTxTime) or 0,
    })
    GLF.SyncEngine:QueueMessage("TX_REQ", payload, "WHISPER", target)
end

function BankScanner:OnSyncTransactionRequest(data, channel, sender)
    if not sender or sender == "" then return end
    if GLF:ShouldDropLegacyPackets() and GLF:IsLegacyClient(sender) then return end
    self:BroadcastRecentTransactions(0, "WHISPER", sender, true)
end

function BankScanner:OnSyncTransaction(data, sender)
    if not data then return end
    local gdb = GLF:GetGuildDB()
    local anyAdded = false

    local function ProcessTx(id, tType, pName, amt, ts, recBy, isManual, note)
        if not id or not pName or not amt then return end
        if isManual and not GLF:IsNameOfficerOrGM(recBy or sender) then
            return
        end
        if gdb.treasury.transactions[id] then return end

        -- Prevent duplicate only if cross-syncing a manual adjustment that was also scanned from bank log within 5m
        for _, existing in pairs(gdb.treasury.transactions) do
            if (isManual ~= existing.isManual) and existing.type == tType and tonumber(existing.amount) == amt and GLF:IsSamePlayer(existing.player, pName) then
                if math.abs((tonumber(existing.timestamp) or 0) - ts) <= 300 then
                    return
                end
            end
        end

        -- Prevent cross-peer duplicate: if an automated bank log entry for (type, player, amount) already exists
        -- within 36 hours recorded by a different peer, drop the redundant multi-peer clone
        if not isManual then
            for _, existing in pairs(gdb.treasury.transactions) do
                if not existing.isManual and existing.type == tType and tonumber(existing.amount) == amt and GLF:IsSamePlayer(existing.player, pName) then
                    local diff = math.abs((tonumber(existing.timestamp) or 0) - ts)
                    if diff <= 129600 and existing.recordedBy and existing.recordedBy ~= (recBy or sender) then
                        return
                    end
                end
            end
        end

        gdb.treasury.transactions[id] = {
            id = id,
            type = tType,
            player = pName,
            amount = amt,
            timestamp = ts,
            recordedBy = recBy or sender,
            note = (note and note ~= "" and note) or nil,
            isManual = isManual and true or false,
        }
        anyAdded = true
    end

    if data.b and data.b ~= "" then
        for raw in string.gmatch(data.b, "([^;]+)") do
            local id, tType, pName, amtStr, tsStr, recBy, manStr, note = string.match(raw, "^([^^]+)%^([^^]+)%^([^^]+)%^(%d+)%^(%d+)%^([^^]*)%^(%d+)%^?(.*)$")
            if id and pName then
                ProcessTx(id, tType, pName, tonumber(amtStr) or 0, tonumber(tsStr) or GetServerTime(), recBy, (manStr == "1"), note)
            end
        end
    elseif data.id and data.player and data.amount then
        local tType = data.type or "deposit"
        local pName = data.player
        local amt = tonumber(data.amount) or 0
        local ts = tonumber(data.timestamp) or GetServerTime()
        local isMan = data.isManual and true or false
        ProcessTx(data.id, tType, pName, amt, ts, data.recordedBy, isMan, data.note)
    end

    if anyAdded then
        GLF.Database:TouchSyncState("TREASURY", sender)
        GLF:Emit("GLF_LEDGER_UPDATED")
    end
end

function BankScanner:PruneOldTransactions()
    local gdb = GLF:GetGuildDB()
    local all = {}
    for id, tx in pairs(gdb.treasury.transactions) do
        table.insert(all, { id = id, ts = tx.timestamp or 0 })
    end
    if #all <= GLF.Config.MAX_LEDGER_HISTORY then return end

    table.sort(all, function(a, b) return a.ts > b.ts end)
    for i = GLF.Config.MAX_LEDGER_HISTORY + 1, #all do
        gdb.treasury.transactions[all[i].id] = nil
    end

    self:DeduplicateTransactions()
end

function BankScanner:TriggerMoneyLogQuery()
    self.isBankInteractionOpen = true
    self:ScanGuildBankBalance()

    local now = GetTime()
    if self.lastQueryTriggeredAt and (now - self.lastQueryTriggeredAt) < 1.5 then
        return
    end
    self.lastQueryTriggeredAt = now

    -- Wait 0.5s so we don't collide with Blizzard_GuildBankUI's initial QueryGuildBankTab() on open,
    -- then query the Money Log tab ONCE cleanly so the server never throttles it!
    C_Timer.After(0.5, function()
        self:ScanGuildBankBalance()
        if QueryGuildBankLog then
            local moneyTab = (tonumber(MAX_GUILDBANK_TABS) or 8) + 1
            pcall(QueryGuildBankLog, moneyTab)
        end
    end)

    C_Timer.After(1.1, function()
        self:ScanGuildBankMoneyLog()
    end)

    C_Timer.After(2.0, function()
        self:ScanGuildBankMoneyLog()
    end)
end

function BankScanner:HookGuildBankFrame()
    if self.guildBankFrameHooked then return end
    if _G.GuildBankFrame and _G.GuildBankFrame.HookScript then
        self.guildBankFrameHooked = true
        _G.GuildBankFrame:HookScript("OnShow", function()
            self:TriggerMoneyLogQuery()
        end)
        _G.GuildBankFrame:HookScript("OnHide", function()
            self.isBankInteractionOpen = false
        end)
    end
end

function BankScanner:DeduplicateTransactions()
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.treasury or not gdb.treasury.transactions then return 0 end

    local txList = {}
    for id, tx in pairs(gdb.treasury.transactions) do
        table.insert(txList, tx)
    end

    table.sort(txList, function(a, b) return (a.timestamp or 0) < (b.timestamp or 0) end)

    local removedCount = 0
    for i = 1, #txList do
        local a = txList[i]
        if a and gdb.treasury.transactions[a.id] then
            local aAmt = tonumber(a.amount) or 0
            local aTs = tonumber(a.timestamp) or 0
            for j = i + 1, #txList do
                local b = txList[j]
                if b and gdb.treasury.transactions[b.id] then
                    local bTs = tonumber(b.timestamp) or 0
                    local timeDiff = math.abs(bTs - aTs)
                    local bAmt = tonumber(b.amount) or 0
                    local isManualPair = (a.isManual ~= b.isManual) and (timeDiff <= 300)
                    local isExactGhostDuplicate = (a.id ~= b.id) and (timeDiff == 0) and (a.recordedBy == b.recordedBy) and not (string.find(a.id, "_%d+$") or string.find(b.id, "_%d+$"))
                    -- Cross-peer bank log duplication: multiple peers (e.g. Wyxell, Symealia, Laxsene, Grayson)
                    -- scanned the same native Blizzard Money Log entry at different hours with coarse timestamps
                    local isCrossPeerBankDuplicate = (not a.isManual and not b.isManual) and (a.recordedBy ~= b.recordedBy) and (timeDiff <= 172800)

                    if (isManualPair or isExactGhostDuplicate or isCrossPeerBankDuplicate) and a.type == b.type and aAmt == bAmt and GLF:IsSamePlayer(a.player, b.player) then
                        gdb.treasury.transactions[b.id] = nil
                        txList[j] = nil
                        removedCount = removedCount + 1
                    end
                end
            end
        end
    end

    if removedCount > 0 then
        GLF:Print(string.format("|cff38D975[Guild Ledger]|r Cleaned |cffFFD700%d|r duplicate legacy bank transactions. Treasury and Contribution rankings restored!", removedCount))
        GLF.Database:TouchSyncState("TREASURY", GLF:GetPlayerShortName())
        GLF:Emit("GLF_LEDGER_UPDATED")
    end
    return removedCount
end

function BankScanner:Init()
    -- Deduplicate any duplicate log entries from concurrent peer scans
    self:DeduplicateTransactions()

    -- 1. Direct Hooks on DepositGuildBankMoney & WithdrawGuildBankMoney (Taint-Free)
    if hooksecurefunc then
        if DepositGuildBankMoney then
            hooksecurefunc("DepositGuildBankMoney", function(copper)
                self:OnDirectPlayerMoneyAction("deposit", copper)
            end)
        end
        if WithdrawGuildBankMoney then
            hooksecurefunc("WithdrawGuildBankMoney", function(copper)
                self:OnDirectPlayerMoneyAction("withdraw", copper)
            end)
        end
    end

    self:HookGuildBankFrame()

    GLF:RegisterGameEvent("ADDON_LOADED", function(_, addonName)
        if addonName == "Blizzard_GuildBankUI" then
            self:HookGuildBankFrame()
        end
    end)

    -- 2. Automatic Money Log Query & Scan whenever any member opens the Guild Bank
    GLF:RegisterGameEvent("GUILDBANKFRAME_OPENED", function()
        self:HookGuildBankFrame()
        self:TriggerMoneyLogQuery()
    end)

    GLF:RegisterGameEvent("GUILDBANKFRAME_CLOSED", function()
        self.isBankInteractionOpen = false
    end)

    -- 16001 Modern PlayerInteractionManager support for Guild Banker (Type 10)
    GLF:RegisterGameEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(_, interactionType)
        local guildBankerType = (Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.GuildBanker) or 10
        if interactionType == guildBankerType then
            self:HookGuildBankFrame()
            self:TriggerMoneyLogQuery()
        end
    end)

    GLF:RegisterGameEvent("GUILDBANKLOG_UPDATE", function()
        self:ScanGuildBankMoneyLog()
    end)

    GLF:RegisterGameEvent("GUILDBANK_UPDATE_MONEY", function()
        self:ScanGuildBankBalance()
        self:TriggerMoneyLogQuery()
    end)
end
