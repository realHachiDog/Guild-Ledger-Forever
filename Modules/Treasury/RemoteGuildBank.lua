-- ============================================================================
-- Guild Ledger: Forever - Modules/Treasury/RemoteGuildBank.lua
-- Remote Guild Bank Viewer & P2P On-Demand Tab Sync (Protocol 2 / GLF2)
-- Allows any guild member to inspect guild bank tabs anywhere in Azeroth
-- without having to stand in front of a physical Guild Banker NPC!
-- ============================================================================

local _, GLF = ...

local RemoteGuildBank = {
    isBankOpen = false,
    lastRequestTime = {},
    lastResponseTime = {},
    lastTabQueryTime = {},
    lastGlobalQueryTime = 0,
    _frameHooked = false,
}
GLF.Modules.RemoteGuildBank = RemoteGuildBank

local MAX_TABS = 6
local SLOTS_PER_TAB = 98 -- 7 rows x 14 columns
local AUTO_REFRESH_STALE_SECS = 300 -- 5 minutes
local TAB_COOLDOWN_SECS = 90        -- 90 seconds per tab
local GLOBAL_COOLDOWN_SECS = 4      -- 4 seconds global throttle

local function GetCurrentTimestamp()
    if GetServerTime and type(GetServerTime) == "function" then
        local st = GetServerTime()
        if st and st > 0 then return st end
    end
    return time()
end

local function SafeGetItemInfo(id)
    if GLF and GLF.Compat and type(GLF.Compat.GetItemInfo) == "function" then
        return GLF.Compat.GetItemInfo(id)
    elseif C_Item and type(C_Item.GetItemInfo) == "function" then
        return C_Item.GetItemInfo(id)
    elseif type(GetItemInfo) == "function" then
        return GetItemInfo(id)
    end
    return nil
end

-- Hidden tooltip for asynchronous item link extraction
local scannerTooltip = nil
local function GetScannerTooltip()
    if not scannerTooltip then
        scannerTooltip = CreateFrame("GameTooltip", "GLF_RemoteBankScannerTooltip", UIParent, "GameTooltipTemplate")
        scannerTooltip:SetOwner(UIParent, "ANCHOR_NONE")
    end
    return scannerTooltip
end

-- ============================================================================
-- Local Database Access
-- ============================================================================
function RemoteGuildBank:GetBankDB()
    local gdb = GLF:GetGuildDB()
    if not gdb then return nil end
    gdb.remoteBank = gdb.remoteBank or {
        lastUpdated = 0,
        updatedBy = "Unknown",
        numTabs = 0,
        tabs = {},
    }
    return gdb.remoteBank
end

function RemoteGuildBank:IsGuildBankOpen()
    if _G.GuildBankFrame and _G.GuildBankFrame:IsShown() then
        return true
    end
    return self.isBankOpen or false
end

-- ============================================================================
-- Binary Serialization (Codec.lua VarInt + SafeBytes)
-- Tab format: [tabIndex: 1 byte] [lastUpdated: 4 bytes] [itemCount: VarInt]
-- Each item:  [slot: 1 byte] [itemID: VarInt] [count: VarInt]
-- ============================================================================
function RemoteGuildBank:SerializeTab(tabIndex, tabData)
    if not GLF.Codec then return "" end
    local writer = GLF.Codec.NewWriter()

    local lastUpdated = tabData.lastUpdated or GetCurrentTimestamp()
    local items = tabData.items or {}
    local validItems = {}
    for slot = 1, SLOTS_PER_TAB do
        local it = items[slot]
        if it and it.id and it.id > 0 then
            table.insert(validItems, { slot = slot, id = it.id, count = it.count or 1 })
        end
    end

    writer:WriteByte(tabIndex)
    writer:WriteUInt32(lastUpdated)
    writer:WriteVarInt(#validItems)

    for _, it in ipairs(validItems) do
        writer:WriteByte(it.slot)
        writer:WriteVarInt(it.id)
        writer:WriteVarInt(it.count)
    end

    return writer:GetSafePayload()
end

function RemoteGuildBank:DeserializeTab(safeStr)
    if not GLF.Codec or not safeStr or safeStr == "" then return nil end
    local reader = GLF.Codec.NewReader(safeStr)
    if not reader then return nil end

    local tabIndex = reader:ReadByte()
    local lastUpdated = reader:ReadUInt32()
    local itemCount = reader:ReadVarInt()

    local items = {}
    for _ = 1, itemCount do
        local slot = reader:ReadByte()
        local itemID = reader:ReadVarInt()
        local count = reader:ReadVarInt()
        if slot and itemID then
            -- Preload item data into client cache
            if C_Item and C_Item.RequestLoadItemDataByID then
                C_Item.RequestLoadItemDataByID(itemID)
            end

            local texture = nil
            if C_Item and C_Item.GetItemIconByID then
                texture = C_Item.GetItemIconByID(itemID)
            end
            if not texture and GetItemIcon then
                texture = GetItemIcon(itemID)
            end

            local itemName, itemLink, itemQuality
            local iName, iLink, iQual = SafeGetItemInfo(itemID)
            if iName then
                itemName = iName
                itemLink = iLink
                itemQuality = iQual
            else
                RemoteGuildBank.pendingItemIDs = RemoteGuildBank.pendingItemIDs or {}
                RemoteGuildBank.pendingItemIDs[itemID] = true
            end

            items[slot] = {
                id = itemID,
                count = count or 1,
                texture = texture,
                link = itemLink or ("item:" .. itemID),
                quality = itemQuality or 1,
                name = itemName or "",
            }
        end
    end

    return {
        tabIndex = tabIndex,
        lastUpdated = lastUpdated,
        items = items,
    }
end

-- ============================================================================
-- Live Guild Bank Scanner (Runs when player visits Guild Banker NPC)
-- ============================================================================
function RemoteGuildBank:ScanCurrentTab()
    if not GetCurrentGuildBankTab then return end
    local tab = GetCurrentGuildBankTab()
    if not tab or tab < 1 or tab > MAX_TABS then return end

    local bdb = self:GetBankDB()
    if not bdb then return end

    local numTabs = (GetNumGuildBankTabs and GetNumGuildBankTabs()) or 0
    if numTabs and numTabs > 0 then
        bdb.numTabs = math.max(bdb.numTabs or 0, numTabs)
    end

    local name, icon, isViewable = nil, nil, true
    if GetGuildBankTabInfo then
        name, icon, isViewable = GetGuildBankTabInfo(tab)
    end
    if isViewable == false then return end

    local myName = GLF:GetPlayerShortName()
    local now = GetCurrentTimestamp()
    local items = {}
    local hasPendingLinks = false
    local scanner = GetScannerTooltip()

    for slot = 1, SLOTS_PER_TAB do
        local itemInfo = nil
        if GetGuildBankItemInfo then
            itemInfo = GetGuildBankItemInfo(tab, slot)
        end

        local texture, count, quality, link, itemID

        -- Handle both modern Table return and Classic multi-value return
        if type(itemInfo) == "table" then
            texture = itemInfo.iconFileID or itemInfo.texture
            count = itemInfo.stackCount or itemInfo.count
            quality = itemInfo.quality
            link = itemInfo.hyperlink
            itemID = itemInfo.itemID
        elseif itemInfo ~= nil then
            texture = itemInfo
            count = select(2, GetGuildBankItemInfo(tab, slot))
            link = GetGuildBankItemLink and GetGuildBankItemLink(tab, slot)
        end

        -- If item exists in slot but hyperlink is not yet cached by client
        if texture and not link and scanner then
            scanner:ClearLines()
            local ok = pcall(scanner.SetGuildBankItem, scanner, tab, slot)
            if ok then
                local _, tLink = scanner:GetItem()
                link = tLink
            end
        end

        if link and not itemID then
            itemID = tonumber(string.match(link, "item:(%d+)"))
        end

        -- Determine quality from SafeGetItemInfo if missing
        if (not quality or quality <= 1) and (link or itemID) then
            local _, _, q = SafeGetItemInfo(link or itemID)
            if q then quality = q end
        end

        local itemName = nil
        if link then
            itemName = string.match(link, "%[(.+)%]")
        end
        if not itemName and itemID then
            itemName = SafeGetItemInfo(itemID)
        end

        if texture then
            if not itemID or itemID <= 0 then
                hasPendingLinks = true
            end

            items[slot] = {
                id = itemID or 0,
                count = count or 1,
                link = link,
                quality = quality or 1,
                texture = texture,
                name = itemName or "",
            }
        end
    end

    bdb.tabs[tab] = {
        name = (name and name ~= "") and name or ("Tab " .. tab),
        icon = (icon and icon ~= "") and icon or "Interface\\Icons\\INV_Misc_Bag_08",
        lastUpdated = now,
        updatedBy = myName,
        items = items,
    }
    bdb.lastUpdated = now
    bdb.updatedBy = myName

    local scannedCount = 0
    for _ in pairs(items) do scannedCount = scannedCount + 1 end
    GLF:Debug(string.format("[RemoteBank] Scanned Tab %d (%s) with %d items (pending=%s).", tab, bdb.tabs[tab].name, scannedCount, tostring(hasPendingLinks)))
    GLF:Emit("GLF_REMOTE_BANK_UPDATED", tab)

    -- If any items lacked full itemlink due to server cache, schedule retry
    if hasPendingLinks and not self._retryScheduled then
        self._retryScheduled = true
        C_Timer.After(0.6, function()
            self._retryScheduled = false
            if self:IsGuildBankOpen() then
                self:ScanCurrentTab()
            end
        end)
    end
end

function RemoteGuildBank:ScanAllVisibleTabs()
    local numTabs = (GetNumGuildBankTabs and GetNumGuildBankTabs()) or 0
    local bdb = self:GetBankDB()
    if not bdb then return end

    if numTabs and numTabs > 0 then
        bdb.numTabs = math.max(bdb.numTabs or 0, numTabs)
    end

    if numTabs > 0 and GetGuildBankTabInfo then
        for t = 1, math.min(MAX_TABS, numTabs) do
            local name, icon, isViewable = GetGuildBankTabInfo(t)
            if isViewable ~= false then
                bdb.tabs[t] = bdb.tabs[t] or {}
                bdb.tabs[t].name = (name and name ~= "") and name or ("Tab " .. t)
                bdb.tabs[t].icon = (icon and icon ~= "") and icon or "Interface\\Icons\\INV_Misc_Bag_08"
            end
        end
    end

    self:ScanCurrentTab()
end

-- ============================================================================
-- Network Synchronization Handlers (GLF2) & Auto-Refresh Flood-Protection
-- ============================================================================
function RemoteGuildBank:CheckAutoRefresh(tabIndex)
    if not IsInGuild() then return end
    if self:IsGuildBankOpen() then return end -- Player is at banker NPC; no network query needed

    local now = GetCurrentTimestamp()
    if (now - (self.lastGlobalQueryTime or 0)) < GLOBAL_COOLDOWN_SECS then
        return
    end

    local bdb = self:GetBankDB()
    if not bdb then return end

    local numTabs = bdb.numTabs or (bdb.tabs and #bdb.tabs) or 1
    if numTabs < 1 then numTabs = 1 end

    tabIndex = tonumber(tabIndex)
    local targetTab = tabIndex

    -- If tabIndex is 0 or nil ("All Tabs"), find the oldest stale tab
    if not targetTab or targetTab <= 0 then
        local oldestTime = now
        local oldestTab = nil
        for t = 1, numTabs do
            local tData = bdb.tabs and bdb.tabs[t]
            local lu = (tData and tData.lastUpdated) or 0
            local lr = (self.lastTabReceivedTime and self.lastTabReceivedTime[t]) or 0
            local isStale = (lu == 0) or (((now - lu) >= AUTO_REFRESH_STALE_SECS) and ((now - lr) >= AUTO_REFRESH_STALE_SECS))
            if isStale and (now - (self.lastTabQueryTime[t] or 0)) >= TAB_COOLDOWN_SECS then
                if lu < oldestTime then
                    oldestTime = lu
                    oldestTab = t
                end
            end
        end
        targetTab = oldestTab
    end

    if not targetTab or targetTab < 1 or targetTab > MAX_TABS then return end

    local tData = bdb.tabs and bdb.tabs[targetTab]
    local lastUpdated = (tData and tData.lastUpdated) or 0
    local lastReceived = (self.lastTabReceivedTime and self.lastTabReceivedTime[targetTab]) or 0

    -- Stale only if we have zero data, OR both the banker scan and the network receive time are older than 5 min
    local isStale = (lastUpdated == 0) or (((now - lastUpdated) >= AUTO_REFRESH_STALE_SECS) and ((now - lastReceived) >= AUTO_REFRESH_STALE_SECS))
    local canQuery = (now - (self.lastTabQueryTime[targetTab] or 0)) >= TAB_COOLDOWN_SECS

    if isStale and canQuery then
        self.lastTabQueryTime[targetTab] = now
        self.lastGlobalQueryTime = now
        self:RequestBankTab(targetTab, true)
    end
end

function RemoteGuildBank:RequestBankTab(tabIndex, silent)
    tabIndex = tonumber(tabIndex) or 1
    if tabIndex < 1 or tabIndex > MAX_TABS then return end

    local now = GetCurrentTimestamp()
    if (now - (self.lastRequestTime[tabIndex] or 0)) < 4 then
        if not silent then
            GLF:Print(string.format("|cff8892A0Bank Tab %d request on cooldown (please wait %ds)...|r", tabIndex, 4 - (now - (self.lastRequestTime[tabIndex] or 0))))
        end
        return
    end
    self.lastRequestTime[tabIndex] = now

    local bdb = self:GetBankDB()
    local myTab = bdb and bdb.tabs and bdb.tabs[tabIndex]
    local myLastUpdated = (myTab and myTab.lastUpdated) or 0

    GLF:Debug(string.format("[RemoteBank] Requesting Tab %d (currentTs=%d) from guild over GLF2 (silent=%s)...", tabIndex, myLastUpdated, tostring(silent)))
    if GLF.SyncEngine and GLF.SyncEngine.QueueMessage then
        GLF.SyncEngine:QueueMessage("BANK_REQ", string.format("%d:%d", tabIndex, myLastUpdated), "GUILD", nil, "BANK_REQ:" .. tabIndex, "GLF2")
    end
end

function RemoteGuildBank:OnSyncBankRequest(body, sender)
    if not body or body == "" then return end
    local tabIndex, reqTs = string.match(body, "^(%d+):?(%d*)$")
    tabIndex = tonumber(tabIndex)
    reqTs = tonumber(reqTs) or 0
    if not tabIndex or tabIndex < 1 or tabIndex > MAX_TABS then return end

    local myName = GLF:GetPlayerShortName()
    local cleanSender = GLF:ShortName(sender)
    if GLF:IsSamePlayer(cleanSender, myName) then return end

    local bdb = self:GetBankDB()
    if not bdb or not bdb.tabs or not bdb.tabs[tabIndex] or not bdb.tabs[tabIndex].items then return end

    local tData = bdb.tabs[tabIndex]
    if not tData.lastUpdated or tData.lastUpdated == 0 then return end

    -- 1. Anti-PingPong: If the requester already has data as fresh or fresher than ours, DO NOT REPLY!
    if reqTs >= tData.lastUpdated then
        return
    end

    -- 2. Anti-PingPong: Never echo a person's own data back to them!
    if tData.updatedBy and GLF:IsSamePlayer(cleanSender, tData.updatedBy) then
        return
    end

    -- 3. Anti-PingPong: Passive peer protection.
    -- If we are not currently at the Banker NPC and we received this tab over network
    -- recently (within 5 minutes), do not relay it unless we have significantly fresher data.
    local now = GetCurrentTimestamp()
    if not self:IsGuildBankOpen() and self.lastTabReceivedTime and self.lastTabReceivedTime[tabIndex] then
        if (now - self.lastTabReceivedTime[tabIndex]) < 300 then
            return
        end
    end

    -- Rate-limit broadcasts for same tab to avoid spamming GUILD channel (prevent duplicate broadcasts within 3 seconds)
    self.lastTabBroadcastTime = self.lastTabBroadcastTime or {}
    local lastBc = self.lastTabBroadcastTime[tabIndex] or 0
    if (now - lastBc) < 3 then return end

    -- Rate-limit responses to same sender (prevent duplicate replies within 3 seconds)
    local lastResp = self.lastResponseTime[cleanSender] or 0
    if (now - lastResp) < 3 then return end
    self.lastResponseTime[cleanSender] = now

    local serialized = self:SerializeTab(tabIndex, tData)
    if not serialized or serialized == "" then return end

    -- Cancel any existing claim timer for this tab
    self.pendingBankClaims = self.pendingBankClaims or {}
    local pending = self.pendingBankClaims[tabIndex]
    if pending then
        pending.cancelled = true
        if pending.timer and pending.timer.Cancel then
            pcall(pending.timer.Cancel, pending.timer)
        end
    end

    -- Random jitter (0.15s - 0.45s) to avoid collisions between multiple peers
    local jitter = math.random(15, 45) / 100
    local claimEntry = {
        lastUpdated = tData.lastUpdated,
        cancelled = false,
    }

    local onTimerFired = function()
        if claimEntry.cancelled then return end
        self.pendingBankClaims[tabIndex] = nil

        self.lastTabBroadcastTime[tabIndex] = GetCurrentTimestamp()

        -- 1. Broadcast BANK_CLAIM on GUILD channel with HIGH priority (routed via HIGH_PRIORITY_TYPES)
        GLF:Debug(string.format("[RemoteBank] Broadcasting BANK_CLAIM for Tab %d (ts=%d) on GUILD...", tabIndex, tData.lastUpdated))
        if GLF.SyncEngine and GLF.SyncEngine.QueueMessage then
            GLF.SyncEngine:QueueMessage("BANK_CLAIM", string.format("%d:%d", tabIndex, tData.lastUpdated), "GUILD", nil, "BANK_CLAIM:" .. tabIndex, "GLF2")

            -- 2. Broadcast serialized BANK_DATA on GUILD channel with NORMAL priority
            -- (All online guild members: requester, outdated peers, and observers receive and merge it)
            GLF:Debug(string.format("[RemoteBank] Broadcasting Tab %d data (%d bytes, ts=%d) over GUILD...", tabIndex, #serialized, tData.lastUpdated))
            GLF.SyncEngine:QueueMessage("BANK_DATA", serialized, "GUILD", nil, "BANK_DATA:" .. tabIndex, "GLF2")
        end
    end

    if C_Timer and C_Timer.NewTimer then
        claimEntry.timer = C_Timer.NewTimer(jitter, onTimerFired)
    else
        claimEntry.timer = C_Timer.After(jitter, onTimerFired)
    end
    self.pendingBankClaims[tabIndex] = claimEntry
end

function RemoteGuildBank:OnSyncBankClaim(body, sender)
    if not body or body == "" then return end
    local tabIndex, claimTs = string.match(body, "^(%d+):?(%d*)$")
    tabIndex = tonumber(tabIndex)
    claimTs = tonumber(claimTs) or 0
    if not tabIndex or tabIndex < 1 or tabIndex > MAX_TABS then return end

    local myName = GLF:GetPlayerShortName()
    local cleanSender = GLF:ShortName(sender)
    if GLF:IsSamePlayer(cleanSender, myName) then return end

    -- Check if we have a pending claim/broadcast timer for this tab
    local pending = self.pendingBankClaims and self.pendingBankClaims[tabIndex]
    if pending then
        -- If peer's claim is as fresh or fresher than ours (claimTs >= pending.lastUpdated):
        -- Cancel our timer and yield to the faster peer!
        if claimTs >= (pending.lastUpdated or 0) then
            GLF:Debug(string.format("[RemoteBank] Yielding Tab %d to peer %s (peerTs=%d >= myTs=%d). Cancelling response timer.", tabIndex, cleanSender, claimTs, pending.lastUpdated or 0))
            pending.cancelled = true
            if pending.timer and pending.timer.Cancel then
                pcall(pending.timer.Cancel, pending.timer)
            end
            self.pendingBankClaims[tabIndex] = nil
        else
            GLF:Debug(string.format("[RemoteBank] Ignoring older claim for Tab %d from %s (peerTs=%d < myTs=%d).", tabIndex, cleanSender, claimTs, pending.lastUpdated or 0))
        end
    end
end

function RemoteGuildBank:OnSyncBankData(body, sender)
    if not body or body == "" then return end
    if InCombatLockdown and InCombatLockdown() then
        self.deferredBankTabs = self.deferredBankTabs or {}
        table.insert(self.deferredBankTabs, { body = body, sender = sender })
        return
    end
    self:ProcessBankData(body, sender)
end

function RemoteGuildBank:ProcessBankData(body, sender)
    if not body or body == "" then return end
    local cleanSender = GLF:ShortName(sender)
    local myName = GLF:GetPlayerShortName()
    if GLF:IsSamePlayer(cleanSender, myName) then return end

    local tabData = self:DeserializeTab(body)
    if not tabData or not tabData.tabIndex then return end

    local tabIndex = tabData.tabIndex
    local now = GetCurrentTimestamp()

    -- If we have a pending claim for this tab and the incoming data is >= our lastUpdated, cancel it!
    local pending = self.pendingBankClaims and self.pendingBankClaims[tabIndex]
    if pending and (tabData.lastUpdated >= (pending.lastUpdated or 0)) then
        pending.cancelled = true
        if pending.timer and pending.timer.Cancel then
            pcall(pending.timer.Cancel, pending.timer)
        end
        self.pendingBankClaims[tabIndex] = nil
    end

    local bdb = self:GetBankDB()
    if not bdb then return end

    -- Timestamp protection: Never overwrite fresher local data with older incoming data!
    local currentTab = bdb.tabs[tabIndex]
    local currentLastUpdated = (currentTab and currentTab.lastUpdated) or 0
    local currentHasItems = currentTab and currentTab.items and next(currentTab.items)
    if tabData.lastUpdated <= currentLastUpdated and currentHasItems then
        return
    end

    -- Mark this tab as fresh from network to stop re-requesting / ping-pong
    self.lastTabReceivedTime = self.lastTabReceivedTime or {}
    self.lastTabReceivedTime[tabIndex] = now
    self.lastTabQueryTime[tabIndex] = now

    bdb.tabs[tabIndex] = bdb.tabs[tabIndex] or {}
    local existingItems = bdb.tabs[tabIndex].items or {}

    -- Merge items: preserve already resolved item names, links, qualities, and textures
    local finalItems = {}
    for slot, newItem in pairs(tabData.items or {}) do
        local oldItem = existingItems[slot]
        if oldItem and oldItem.id == newItem.id then
            if (not newItem.name or newItem.name == "") and oldItem.name and oldItem.name ~= "" then
                newItem.name = oldItem.name
            end
            if (not newItem.link or string.sub(newItem.link, 1, 5) ~= "|cff") and oldItem.link and string.sub(oldItem.link, 1, 5) == "|cff" then
                newItem.link = oldItem.link
            end
            if (not newItem.quality or newItem.quality <= 1) and oldItem.quality and oldItem.quality > 1 then
                newItem.quality = oldItem.quality
            end
            if not newItem.texture and oldItem.texture then
                newItem.texture = oldItem.texture
            end
        end
        finalItems[slot] = newItem
    end

    bdb.tabs[tabIndex].items = finalItems
    bdb.tabs[tabIndex].lastUpdated = tabData.lastUpdated
    bdb.tabs[tabIndex].updatedBy = cleanSender
    bdb.lastUpdated = math.max(bdb.lastUpdated or 0, tabData.lastUpdated)
    bdb.updatedBy = cleanSender

    local count = 0
    for _ in pairs(finalItems) do count = count + 1 end
    GLF:Debug(string.format("[RemoteBank] Received Tab %d from %s (%d items).", tabIndex, cleanSender, count))
    GLF:Emit("GLF_REMOTE_BANK_UPDATED", tabIndex)
end

-- ============================================================================
-- Hooking and Lifecycle Integration
-- ============================================================================
function RemoteGuildBank:HookGuildBankFrame()
    if self._frameHooked then return end
    if _G.GuildBankFrame and _G.GuildBankFrame.HookScript then
        self._frameHooked = true
        _G.GuildBankFrame:HookScript("OnShow", function()
            self.isBankOpen = true
            C_Timer.After(0.3, function() self:ScanAllVisibleTabs() end)
            C_Timer.After(0.8, function() self:ScanCurrentTab() end)
        end)
        _G.GuildBankFrame:HookScript("OnHide", function()
            self.isBankOpen = false
        end)

        -- Hook Blizzard tab buttons safely for instant tab scanning
        for i = 1, MAX_TABS do
            local bTab = _G["GuildBankTab" .. i] or (_G.GuildBankFrame and _G.GuildBankFrame["Tab" .. i])
            local btn = _G["GuildBankTab" .. i .. "Button"] or (bTab and bTab.Button)
            if not btn and bTab and bTab.IsObjectType and (bTab:IsObjectType("Button") or bTab:IsObjectType("CheckButton")) then
                btn = bTab
            end
            if btn and btn.HookScript and btn.HasScript and btn:HasScript("OnClick") then
                pcall(function()
                    btn:HookScript("OnClick", function()
                        C_Timer.After(0.25, function() RemoteGuildBank:ScanCurrentTab() end)
                        C_Timer.After(0.75, function() RemoteGuildBank:ScanCurrentTab() end)
                    end)
                end)
            end
        end
    end
end

function RemoteGuildBank:Init()
    self:HookGuildBankFrame()

    GLF:RegisterGameEvent("ADDON_LOADED", function(_, addonName)
        if addonName == "Blizzard_GuildBankUI" then
            self:HookGuildBankFrame()
        end
    end)

    GLF:RegisterGameEvent("GUILDBANKFRAME_OPENED", function()
        self.isBankOpen = true
        self:HookGuildBankFrame()
        C_Timer.After(0.3, function() self:ScanAllVisibleTabs() end)
        C_Timer.After(0.8, function() self:ScanCurrentTab() end)
        C_Timer.After(1.5, function() self:ScanCurrentTab() end)
    end)

    GLF:RegisterGameEvent("GUILDBANKFRAME_CLOSED", function()
        self.isBankOpen = false
    end)

    local guildBankerType = (Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.GuildBanker) or 10
    GLF:RegisterGameEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(_, interactionType)
        if interactionType == guildBankerType then
            self.isBankOpen = true
            self:HookGuildBankFrame()
            C_Timer.After(0.4, function() self:ScanAllVisibleTabs() end)
            C_Timer.After(1.0, function() self:ScanCurrentTab() end)
        end
    end)

    GLF:RegisterGameEvent("GUILDBANKBAGSLOTS_CHANGED", function()
        if self:IsGuildBankOpen() then
            self:ScanCurrentTab()
        end
    end)

    GLF:RegisterGameEvent("GUILDBANK_UPDATE_TABS", function()
        if self:IsGuildBankOpen() then
            self:ScanAllVisibleTabs()
        end
    end)

    if hooksecurefunc then
        pcall(hooksecurefunc, "SetCurrentGuildBankTab", function()
            C_Timer.After(0.2, function() RemoteGuildBank:ScanCurrentTab() end)
            C_Timer.After(0.7, function() RemoteGuildBank:ScanCurrentTab() end)
        end)
    end

    -- Initial delayed check in case bank was already open before addon loaded or after reload
    C_Timer.After(1.0, function()
        if self:IsGuildBankOpen() then
            self.isBankOpen = true
            self:ScanAllVisibleTabs()
        end
    end)

    -- Asynchronously resolve item names, links, and qualities when server sends item data
    GLF:RegisterGameEvent("GET_ITEM_INFO_RECEIVED", function(_, itemID, success)
        if not itemID or not success then return end
        if not RemoteGuildBank.pendingItemIDs or not RemoteGuildBank.pendingItemIDs[itemID] then
            return
        end
        local bdb = RemoteGuildBank:GetBankDB()
        if not bdb or not bdb.tabs then return end

        local updatedAny = false
        for tIndex, tab in pairs(bdb.tabs) do
            if tab and tab.items then
                for slot, it in pairs(tab.items) do
                    if it and it.id == itemID then
                        local iName, iLink, iQual, _, _, _, _, _, _, iTex = SafeGetItemInfo(itemID)
                        if iName and iName ~= "" then
                            it.name = iName
                            it.link = iLink or it.link
                            it.quality = iQual or it.quality
                            if iTex then it.texture = iTex end
                            updatedAny = true
                        end
                    end
                end
            end
        end

        if updatedAny then
            RemoteGuildBank.pendingItemIDs[itemID] = nil
            if not RemoteGuildBank._refreshPending then
                RemoteGuildBank._refreshPending = true
                C_Timer.After(0.2, function()
                    RemoteGuildBank._refreshPending = false
                    GLF:Emit("GLF_REMOTE_BANK_UPDATED")
                end)
            end
        end
    end)

    -- Combat Gating: process any deferred bank data payloads received during combat
    GLF:RegisterGameEvent("PLAYER_REGEN_ENABLED", function()
        if RemoteGuildBank.deferredBankTabs and #RemoteGuildBank.deferredBankTabs > 0 then
            local queue = RemoteGuildBank.deferredBankTabs
            RemoteGuildBank.deferredBankTabs = {}
            for _, entry in ipairs(queue) do
                RemoteGuildBank:ProcessBankData(entry.body, entry.sender)
            end
        end
    end)

    -- Register network handlers with SyncEngine
    if GLF.SyncEngine and GLF.SyncEngine.RegisterHandler then
        GLF.SyncEngine:RegisterHandler("BANK_REQ", function(_, body, channel, sender)
            self:OnSyncBankRequest(body, sender)
        end)
        GLF.SyncEngine:RegisterHandler("BANK_CLAIM", function(_, body, channel, sender)
            self:OnSyncBankClaim(body, sender)
        end)
        GLF.SyncEngine:RegisterHandler("BANK_DATA", function(_, body, channel, sender)
            self:OnSyncBankData(body, sender)
        end)
    end
end
