-- ============================================================================
-- Guild Ledger: Forever - Core/PublicAPI.lua
-- Stable, Read-Only Public Lua API (`_G.GuildLedgerAPI`) for WeakAuras & Addons
-- Security: Strictly read-only queries + local GPS/waypoint helpers only.
-- Never exposes SyncEngine write/broadcast or Policy mutation internals.
-- ============================================================================

local _, GLF = ...

local API = {
    API_VERSION = 2,
}

local ALLOWED_PUBLIC_EVENTS = {
    GLF_LEDGER_UPDATED      = true,
    GLF_ALTS_UPDATED        = true,
    GLF_ACHIEVEMENT_UNLOCKED = true,
    GLF_POLICY_UPDATED      = true,
    GLF_RANK_BADGES_UPDATED = true,
    GLF_SYNC_STATE_CHANGED  = true,
}

-- ============================================================================
-- 1. Version & Metadata
-- ============================================================================
function API:GetVersion()
    return GLF.version or "1.7.6"
end

function API:GetAPIVersion()
    return self.API_VERSION
end

-- ============================================================================
-- 2. Main / Alt Identity & Rank Badges
-- ============================================================================
function API:GetMain(charName)
    if not charName or charName == "" then return nil end
    if GLF.GetMainForCharacter then
        return GLF:GetMainForCharacter(charName)
    end
    return nil
end

function API:GetAlts(mainName)
    local out = {}
    if not mainName or mainName == "" then return out end
    local gdb = GLF.GetGuildDB and GLF:GetGuildDB()
    local altMap = gdb and gdb.alts and gdb.alts.altToMain
    if type(altMap) ~= "table" then return out end
    for altName, mappedMain in pairs(altMap) do
        if mappedMain and GLF:IsSamePlayer(mappedMain, mainName) then
            table.insert(out, altName)
        end
    end
    table.sort(out)
    return out
end

function API:IsSameAccount(nameA, nameB)
    if not nameA or not nameB or nameA == "" or nameB == "" then return false end
    if GLF:IsSamePlayer(nameA, nameB) then return true end
    local mainA = self:GetMain(nameA) or (GLF.ShortName and GLF:ShortName(nameA)) or nameA
    local mainB = self:GetMain(nameB) or (GLF.ShortName and GLF:ShortName(nameB)) or nameB
    return GLF:IsSamePlayer(mainA, mainB)
end

function API:GetRankBadge(playerNameOrRankIndex)
    local rankIndex = tonumber(playerNameOrRankIndex)
    if not rankIndex and type(playerNameOrRankIndex) == "string" and playerNameOrRankIndex ~= "" then
        local rosterMap = GLF.GetAllGuildRosterMap and GLF:GetAllGuildRosterMap()
        local short = (GLF.ShortName and GLF:ShortName(playerNameOrRankIndex)) or playerNameOrRankIndex
        local r = rosterMap and rosterMap[short]
        if not r and rosterMap then
            for _, info in pairs(rosterMap) do
                if info.name and GLF:IsSamePlayer(info.name, short) then
                    r = info
                    break
                end
            end
        end
        rankIndex = r and tonumber(r.rankIndex)
    end
    if not rankIndex then return nil, nil end
    local tex = GLF.GetRankBadgeTexture and GLF:GetRankBadgeTexture(rankIndex) or nil
    local name = GLF.GetRankBadgeName and GLF:GetRankBadgeName(rankIndex) or nil
    return tex, name
end

-- ============================================================================
-- 3. Multimodal Travel GPS & Transit
-- ============================================================================
function API:SetWaypoint(mapID, x, y, label)
    mapID = tonumber(mapID)
    x = tonumber(x)
    y = tonumber(y)
    if not mapID or not x or not y then return false end
    -- Accept either 0..1 normalized or 0..100 percentage coordinates
    if x > 1 or y > 1 then
        x = x / 100
        y = y / 100
    end
    if x < 0 or x > 1 or y < 0 or y > 1 then return false end

    if C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
        local pt = UiMapPoint.CreateFromCoordinates(mapID, x, y)
        if pt then
            C_Map.SetUserWaypoint(pt)
            if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
                C_SuperTrack.SetSuperTrackedUserWaypoint(true)
            end
        end
    end
    local router = GLF.Modules and GLF.Modules.MultimodalRouter
    if router and router.RouteToUserWaypoint then
        router:RouteToUserWaypoint(false, label)
        return true
    end
    return false
end

function API:ClearWaypoint()
    local router = GLF.Modules and GLF.Modules.MultimodalRouter
    if router and router.ClearJourney then
        router:ClearJourney()
    end
    if C_Map and C_Map.ClearUserWaypoint then
        pcall(C_Map.ClearUserWaypoint)
    end
    return true
end

function API:RouteToGuildMember(playerName, label)
    if not playerName or playerName == "" then return false end
    local router = GLF.Modules and GLF.Modules.MultimodalRouter
    if router and router.RouteToMember then
        return router:RouteToMember(playerName, label, false) and true or false
    end
    return false
end

function API:GetActiveJourney()
    local router = GLF.Modules and GLF.Modules.MultimodalRouter
    local j = router and router.GetActiveJourney and router:GetActiveJourney()
    if not j then return nil end
    return {
        label = j.destName or j.label or "",
        totalETA = j.totalETA or j.eta or 0,
        stepsCount = (j.steps and #j.steps) or 0,
    }
end

function API:GetTransitNextArrival(kind, id, side)
    local tm = GLF.Modules and GLF.Modules.TransitManager
    if tm and tm.GetNextArrival then
        return tm:GetNextArrival(kind, id, side)
    end
    return nil
end

function API:GetTransitCaption(kind, id, side)
    local tm = GLF.Modules and GLF.Modules.TransitManager
    if tm and tm.GetCaption then
        return tm:GetCaption(kind, id, side)
    end
    return nil
end

-- ============================================================================
-- 4. Read-Only Guild State (Treasury, Leveling, Layering)
-- ============================================================================
function API:GetGuildBankBalance()
    local gdb = GLF.GetGuildDB and GLF:GetGuildDB()
    if not (gdb and gdb.treasury) then return 0, 0 end
    return gdb.treasury.bankBalanceCopper or 0, gdb.treasury.bankBalanceUpdatedAt or 0
end

function API:GetActiveCampaign()
    local dm = GLF.Modules and GLF.Modules.DonateManager
    if not (dm and dm.GetLeaderboardAndSummary) then return nil end
    local ok, summary = pcall(dm.GetLeaderboardAndSummary, dm, "CAMPAIGN")
    if not ok or not summary then return nil end
    return {
        active = summary.hasActiveGoal == true,
        title = (summary.campaign and summary.campaign.title) or "",
        collectedCopper = summary.collectedCopper or 0,
        goalCopper = summary.goalCopper or 0,
        progressPercent = summary.progressPercent or 0,
    }
end

function API:GetGuildLevel()
    local am = GLF.Modules and GLF.Modules.AchievementManager
    if not (am and am.RecalculateGuildXP) then return 1, 0, 1, 0, 0, "Guild" end
    local level, inLevel, needed, pct, totalXP = am:RecalculateGuildXP()
    local tier = GLF.Data and GLF.Data.GetTierForLevel and GLF.Data.GetTierForLevel(level)
    return level or 1, inLevel or 0, needed or 1, pct or 0, totalXP or 0, (tier and tier.title) or "Guild"
end

function API:GetCurrentLayer()
    local lm = GLF.Modules and GLF.Modules.LayerManager
    if not lm then return 1, nil end
    local layer = (lm.GetCurrentLayer and lm:GetCurrentLayer()) or 1
    local shard = (lm.GetCurrentShard and lm:GetCurrentShard()) or nil
    return layer, shard
end

function API:GetMemberLayer(playerName)
    if not playerName or playerName == "" then return nil end
    local lm = GLF.Modules and GLF.Modules.LayerManager
    if lm and lm.peerLayers then
        local short = (GLF.ShortName and GLF:ShortName(playerName)) or playerName
        local entry = lm.peerLayers[short] or lm.peerLayers[string.lower(short)]
        if entry then return entry.layer end
    end
    return nil
end

-- ============================================================================
-- 5. RBAC Permissions & Role Queries (Read-Only)
-- ============================================================================
function API:HasPermission(playerName, permKey)
    if GLF.HasPermission then
        return GLF:HasPermission(playerName, permKey) == true
    end
    return false
end

function API:GetMemberRole(playerName)
    if GLF.GetMemberGuildRole then
        return GLF:GetMemberGuildRole(playerName) or "MEMBER"
    end
    return "MEMBER"
end

-- ============================================================================
-- 6. Safe Public Event Subscription (Allowlisted + pcall-isolated)
-- ============================================================================
function API:RegisterCallback(eventName, callback)
    if type(eventName) ~= "string" or type(callback) ~= "function" then
        return false
    end
    if not ALLOWED_PUBLIC_EVENTS[eventName] then
        return false
    end
    GLF:On(eventName, function(...)
        pcall(callback, eventName, ...)
    end)
    return true
end

-- ============================================================================
-- 7. Crafting Directory & Work Order UI Bridge (Read + Safe Prefill Only)
-- ============================================================================
function API:FindGuildCrafters(itemName, professionName)
    local out = {}
    if not IsInGuild() then return out end
    local scanner = GLF.Modules and GLF.Modules.RecipeScanner
    if not (scanner and scanner.SearchGuildProfessions) then return out end

    local myName = (GLF.GetPlayerShortName and GLF:GetPlayerShortName()) or ""
    local seen = {}
    local itemQ = (type(itemName) == "string") and string.lower(strtrim(itemName)) or ""
    local profF = (type(professionName) == "string" and professionName ~= "") and professionName or "ALL"

    local function pushMatches(results, requireRecipeMatch)
        if type(results) ~= "table" then return end
        for i = 1, #results do
            local entry = results[i]
            local pName = entry and entry.player
            if pName and pName ~= "" and not seen[pName] and not (GLF.IsSamePlayer and GLF:IsSamePlayer(pName, myName)) then
                local knows = false
                if requireRecipeMatch and itemQ ~= "" and type(entry.professions) == "table" then
                    for j = 1, #entry.professions do
                        local mp = entry.professions[j]
                        if mp and type(mp.matchedRecipes) == "table" then
                            for k = 1, #mp.matchedRecipes do
                                local rn = mp.matchedRecipes[k]
                                if type(rn) == "string" and string.find(string.lower(rn), itemQ, 1, true) then
                                    knows = true
                                    break
                                end
                            end
                        end
                        if knows then break end
                    end
                end
                if (not requireRecipeMatch) or knows then
                    seen[pName] = true
                    out[#out + 1] = {
                        player      = pName,
                        class       = entry.class or "WARRIOR",
                        online      = entry.online == true,
                        rank        = tonumber(entry.maxRank) or 0,
                        knowsRecipe = knows,
                    }
                end
            end
        end
    end

    if itemQ ~= "" then
        local okR, byRecipe = pcall(scanner.SearchGuildProfessions, scanner, itemName, profF, false, true, false)
        if okR then pushMatches(byRecipe, true) end
    end

    if profF ~= "ALL" and #out < 10 then
        local okP, byProf = pcall(scanner.SearchGuildProfessions, scanner, "", profF, false, true, false)
        if okP then pushMatches(byProf, false) end
    end

    table.sort(out, function(a, b)
        if a.knowsRecipe ~= b.knowsRecipe then return a.knowsRecipe end
        if a.online ~= b.online then return a.online end
        if a.rank ~= b.rank then return a.rank > b.rank end
        return a.player < b.player
    end)

    while #out > 10 do
        out[#out] = nil
    end
    return out
end

function API:OpenWorkOrder(opts)
    if not IsInGuild() or type(opts) ~= "table" then return false end
    if type(opts.itemName) ~= "string" or opts.itemName == "" then return false end
    if not (GLF.UI and GLF.UI.OpenView) then return false end

    GLF.UI:OpenView("WORKORDERS")
    local view = GLF.Views and GLF.Views["WORKORDERS"]
    if view and view.PrefillOrder then
        view:PrefillOrder(opts.itemName, opts.profession, opts.haveMats, opts.isDirect, opts.targetCrafter, opts.note)
        return true
    end
    return false
end

-- Expose public facade globally
_G.GuildLedgerAPI = API
GLF.PublicAPI = API
