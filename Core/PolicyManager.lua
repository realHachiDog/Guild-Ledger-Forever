-- ============================================================================
-- Guild Ledger: Forever - Core/PolicyManager.lua
-- Role-Based Access Control (RBAC) & Per-Member Permission Policy Engine
-- Zero-external-lib, deterministic hash, alt-inheritance, GM/Officer + Quorum sync
-- ============================================================================

local _, GLF = ...

local PolicyManager = {}
GLF.PolicyManager = PolicyManager

-- Pure Lua 5.1 bitwise helpers (uses WoW built-in `bit` library when available)
local band = (bit and bit.band) or function(a, b)
    local res, bitVal = 0, 1
    while a > 0 and b > 0 do
        if (a % 2 == 1) and (b % 2 == 1) then res = res + bitVal end
        a = math.floor(a / 2)
        b = math.floor(b / 2)
        bitVal = bitVal * 2
    end
    return res
end

local bor = (bit and bit.bor) or function(a, b)
    local res, bitVal = 0, 1
    while a > 0 or b > 0 do
        if (a % 2 == 1) or (b % 2 == 1) then res = res + bitVal end
        a = math.floor(a / 2)
        b = math.floor(b / 2)
        bitVal = bitVal * 2
    end
    return res
end

local function bclear(mask, bitVal)
    if band(mask, bitVal) ~= 0 then
        return mask - bitVal
    end
    return mask
end

-- ============================================================================
-- Permission Bitmask Catalog
-- ============================================================================
PolicyManager.PERMS = {
    CAMP_SET     = 1,    -- 0x0001: Create / edit / close Treasury Campaign Goals
    RAID_MANAGE  = 2,    -- 0x0002: Create / edit / delete Raid Calendar events
    BADGE_EDIT   = 4,    -- 0x0004: Edit Guild Rank Chat Badges
    BANK_MANUAL  = 8,    -- 0x0008: Manual Treasury Ledger entries
    WORDER_POST  = 16,   -- 0x0010: Post / update Work Orders
    LFG_POST     = 32,   -- 0x0020: Post LFG groups / solo queue
    QHELP_POST   = 64,   -- 0x0040: Post "I Need Help" quest assistance requests
    RUN_SCHEDULE = 128,  -- 0x0080: Schedule / edit / delete Dungeon & Raid Runs
    POLICY_EDIT  = 256,  -- 0x0100: Edit Guild Policy (GM always has this)
}

PolicyManager.ALL_PERMS_MASK = 511 -- 0x01FF
PolicyManager.DEFAULT_OFFICER_MASK = 255 -- All except POLICY_EDIT (GM grants POLICY_EDIT explicitly if desired)
PolicyManager.DEFAULT_MEMBER_MASK  = 16 + 32 + 64 + 128 -- WORDER_POST | LFG_POST | QHELP_POST | RUN_SCHEDULE

-- Permissions that default to Officer/GM-only when policy.rev == 0
local OFFICER_DEFAULT_PERMS = {
    CAMP_SET    = true,
    RAID_MANAGE = true,
    BADGE_EDIT  = true,
    BANK_MANUAL = true,
    POLICY_EDIT = true,
}

-- ============================================================================
-- Internal Helpers: Canonical Name, Roster Rank & Alt-to-Main Resolution
-- ============================================================================
local function NormalizeKey(name)
    if not name or name == "" then return nil end
    local short = (GLF.ShortName and GLF:ShortName(name)) or name:match("^([^%-]+)") or name
    return string.lower(short)
end

local function ResolveMemberRankInfo(name)
    local isSelf = (not name) or (name == "") or (GLF.IsSamePlayer and GLF:IsSamePlayer(name, GLF:GetPlayerShortName()))
    if isSelf then
        if not IsInGuild() then
            return 0, true, true
        end
        local _, _, rankIndex = GetGuildInfo("player")
        local rIdx = tonumber(rankIndex) or 99
        local isGM = (GLF.IsPlayerGuildMaster and GLF:IsPlayerGuildMaster()) or (rIdx == 0)
        local isOfficer = isGM or (GLF.IsPlayerOfficerOrGM and GLF:IsPlayerOfficerOrGM()) or false
        return rIdx, isGM, isOfficer
    end

    if not IsInGuild() then
        return 99, false, false
    end

    local rosterMap = GLF.GetAllGuildRosterMap and GLF:GetAllGuildRosterMap() or {}
    local short = (GLF.ShortName and GLF:ShortName(name)) or name
    local r = rosterMap[short]
    if not r then
        for _, info in pairs(rosterMap) do
            if info.name and GLF:IsSamePlayer(info.name, name) then
                r = info
                break
            end
        end
    end
    if not r then
        return nil, false, false
    end

    local rIdx = tonumber(r.rankIndex) or 99
    local perms = GLF.GetRankPermissions and GLF:GetRankPermissions(rIdx)
    local isGM = (rIdx == 0) or (perms and perms.isGM) or false
    local isOfficer = isGM or (perms and perms.isOfficer) or false
    return rIdx, isGM, isOfficer
end

local function ResolveMainKey(gdb, shortName)
    if not (gdb and gdb.alts and gdb.alts.altToMain and shortName) then return nil end
    local altMap = gdb.alts.altToMain
    local direct = altMap[shortName]
    if direct and direct ~= "" then
        return NormalizeKey(direct)
    end
    local lowerTarget = string.lower(shortName)
    for altName, mainName in pairs(altMap) do
        if string.lower(altName) == lowerTarget and mainName and mainName ~= "" then
            return NormalizeKey(mainName)
        end
    end
    return nil
end

-- ============================================================================
-- Deterministic Canonical Serialization & 6-Char Hex Hash
-- ============================================================================
local function SerializeNumericMap(tbl)
    if type(tbl) ~= "table" then return "" end
    local keys = {}
    for k, v in pairs(tbl) do
        local nk = tonumber(k)
        local nv = tonumber(v)
        if nk and nv then
            table.insert(keys, nk)
        end
    end
    table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do
        table.insert(parts, tostring(k) .. ":" .. tostring(math.floor(tonumber(tbl[k]) or 0)))
    end
    return table.concat(parts, ",")
end

local function SerializeStringMap(tbl)
    if type(tbl) ~= "table" then return "" end
    local keys = {}
    for k, v in pairs(tbl) do
        local nv = math.floor(tonumber(v) or 0)
        if type(k) == "string" and k ~= "" and nv > 0 then
            table.insert(keys, string.lower(k))
        end
    end
    table.sort(keys)
    local seen = {}
    local parts = {}
    for _, k in ipairs(keys) do
        if not seen[k] then
            seen[k] = true
            local val = tbl[k]
            if val == nil then
                for ok, ov in pairs(tbl) do
                    if type(ok) == "string" and string.lower(ok) == k then
                        val = ov
                        break
                    end
                end
            end
            local nv = math.floor(tonumber(val) or 0)
            if nv > 0 then
                -- Strip delimiters from name for wire safety
                local safeName = string.gsub(k, "[,:|;=%s]", "")
                if safeName ~= "" then
                    table.insert(parts, safeName .. ":" .. tostring(nv))
                end
            end
        end
    end
    return table.concat(parts, ",")
end

local function BuildCanonicalString(pol)
    local rev = math.floor(tonumber(pol and pol.rev) or 0)
    local rm = SerializeNumericMap(pol and pol.rankMasks)
    local ua = SerializeStringMap(pol and pol.userAllow)
    local ud = SerializeStringMap(pol and pol.userDeny)
    return string.format("rev=%d|rm=%s|ua=%s|ud=%s", rev, rm, ua, ud)
end

function PolicyManager:ComputeHash(pol)
    if not pol or (tonumber(pol.rev) or 0) <= 0 then
        return ""
    end
    local canonical = BuildCanonicalString(pol)
    local fullHash = (GLF.HashString and GLF:HashString(canonical)) or "000000"
    return string.lower(string.sub(tostring(fullHash), 1, 6))
end

function PolicyManager:GetPolicy()
    local gdb = GLF:GetGuildDB()
    if not gdb then return nil end
    if type(gdb.policy) ~= "table" then
        gdb.policy = {
            rev = 0,
            updatedAt = 0,
            updatedBy = "",
            hash = "",
            rankMasks = {},
            userAllow = {},
            userDeny = {},
        }
    end
    return gdb.policy
end

-- Returns compact "rev:hash6" string for STATE heartbeat, or nil when rev == 0 (0 bytes overhead!)
function PolicyManager:GetStateTag()
    local pol = self:GetPolicy()
    if not pol then return nil end
    local rev = math.floor(tonumber(pol.rev) or 0)
    if rev <= 0 then return nil end
    local h = pol.hash
    if not h or #h ~= 6 then
        h = self:ComputeHash(pol)
        pol.hash = h
    end
    return tostring(rev) .. ":" .. h
end

function PolicyManager:ParseStateTag(tag)
    if type(tag) ~= "string" or tag == "" then return 0, "" end
    local revStr, hashStr = string.match(tag, "^(%d+):([%x]+)$")
    local rev = tonumber(revStr) or 0
    if rev <= 0 or not hashStr or #hashStr ~= 6 then
        return 0, ""
    end
    return rev, string.lower(hashStr)
end

function PolicyManager:SerializePolicy(pol)
    pol = pol or self:GetPolicy()
    if not pol then return nil end
    local rev = math.floor(tonumber(pol.rev) or 0)
    if rev <= 0 then return nil end
    local h = self:ComputeHash(pol)
    pol.hash = h
    local ts = math.floor(tonumber(pol.updatedAt) or 0)
    local by = string.gsub(tostring(pol.updatedBy or ""), "[|;=\r\n]", "")
    local rm = SerializeNumericMap(pol.rankMasks)
    local ua = SerializeStringMap(pol.userAllow)
    local ud = SerializeStringMap(pol.userDeny)
    return string.format("rev=%d|ts=%d|by=%s|h=%s|rm=%s|ua=%s|ud=%s", rev, ts, by, h, rm, ua, ud)
end

function PolicyManager:DeserializePolicy(wire)
    if type(wire) ~= "string" or wire == "" then return nil, "empty" end
    local kv = {}
    for part in string.gmatch(wire, "([^|]+)") do
        local k, v = string.match(part, "^([^=]+)=(.*)$")
        if k then kv[k] = v end
    end

    local rev = math.floor(tonumber(kv.rev) or 0)
    if rev <= 0 then return nil, "invalid_rev" end

    local pol = {
        rev = rev,
        updatedAt = math.floor(tonumber(kv.ts) or 0),
        updatedBy = kv.by or "",
        hash = string.lower(kv.h or ""),
        rankMasks = {},
        userAllow = {},
        userDeny = {},
    }

    if kv.rm and kv.rm ~= "" then
        for entry in string.gmatch(kv.rm, "([^,]+)") do
            local rk, mv = string.match(entry, "^(%d+):(%d+)$")
            if rk and mv then
                pol.rankMasks[tonumber(rk)] = band(tonumber(mv), self.ALL_PERMS_MASK)
            end
        end
    end

    if kv.ua and kv.ua ~= "" then
        for entry in string.gmatch(kv.ua, "([^,]+)") do
            local nm, mv = string.match(entry, "^([^:]+):(%d+)$")
            if nm and mv then
                pol.userAllow[string.lower(nm)] = band(tonumber(mv), self.ALL_PERMS_MASK)
            end
        end
    end

    if kv.ud and kv.ud ~= "" then
        for entry in string.gmatch(kv.ud, "([^,]+)") do
            local nm, mv = string.match(entry, "^([^:]+):(%d+)$")
            if nm and mv then
                pol.userDeny[string.lower(nm)] = band(tonumber(mv), self.ALL_PERMS_MASK)
            end
        end
    end

    local expectedHash = self:ComputeHash(pol)
    if pol.hash ~= expectedHash then
        return nil, "hash_mismatch"
    end
    return pol, nil
end

-- ============================================================================
-- Core Permission Resolver (with Alt-Inheritance & GM Failsafe)
-- ============================================================================
function PolicyManager:HasPermission(playerName, permKey)
    local bitVal = self.PERMS[permKey]
    if not bitVal then return false end

    local rIdx, isGM, isOfficer = ResolveMemberRankInfo(playerName)

    -- 1. Guild Master Failsafe: Rank 0 / GM can NEVER be locked out of any feature
    if isGM then
        return true
    end

    local gdb = GLF:GetGuildDB()
    local pol = gdb and gdb.policy

    -- 2. Default-Open Legacy Mode (rev == 0): 100% identical to pre-RBAC behavior
    if not pol or (tonumber(pol.rev) or 0) <= 0 then
        if OFFICER_DEFAULT_PERMS[permKey] then
            return isOfficer
        end
        return true
    end

    -- 3. Per-Member Overrides (Direct character check, then linked Main inheritance)
    local shortName = (not playerName or playerName == "") and (GLF.GetPlayerShortName and GLF:GetPlayerShortName())
        or ((GLF.ShortName and GLF:ShortName(playerName)) or playerName)
    local lowerName = NormalizeKey(shortName)

    local uDeny = pol.userDeny or {}
    local uAllow = pol.userAllow or {}

    if lowerName then
        if uDeny[lowerName] and band(uDeny[lowerName], bitVal) ~= 0 then
            return false
        end
        if uAllow[lowerName] and band(uAllow[lowerName], bitVal) ~= 0 then
            return true
        end

        local mainKey = ResolveMainKey(gdb, shortName)
        if mainKey and mainKey ~= lowerName then
            if uDeny[mainKey] and band(uDeny[mainKey], bitVal) ~= 0 then
                return false
            end
            if uAllow[mainKey] and band(uAllow[mainKey], bitVal) ~= 0 then
                return true
            end
        end
    end

    -- 4. Per-Rank Bitmask
    if rIdx ~= nil and pol.rankMasks and pol.rankMasks[rIdx] ~= nil then
        return band(tonumber(pol.rankMasks[rIdx]) or 0, bitVal) ~= 0
    end

    -- 5. Fallback Default for ranks not explicitly listed in rankMasks
    if OFFICER_DEFAULT_PERMS[permKey] then
        return isOfficer
    end
    return true
end

function GLF:HasPermission(playerName, permKey)
    return PolicyManager:HasPermission(playerName, permKey)
end

-- ============================================================================
-- Policy Mutation & Inbound Verification (GM/Officer Direct or 3-Peer Quorum)
-- ============================================================================
function PolicyManager:CanLocalPlayerEditPolicy()
    return self:HasPermission(nil, "POLICY_EDIT")
end

-- Applies an incoming POLICY wire packet.
-- Regular member relays are ONLY accepted when `isQuorumVerified == true` (3+ distinct peers agreed on rev:hash).
function PolicyManager:ApplyIncomingPolicy(wire, sender, isQuorumVerified)
    local incoming, err = self:DeserializePolicy(wire)
    if not incoming then
        GLF:Debug("PolicyManager: Rejected POLICY from " .. tostring(sender) .. " (" .. tostring(err) .. ")")
        return false, err
    end

    local isAuthority = (sender and GLF.IsNameOfficerOrGM and GLF:IsNameOfficerOrGM(sender)) or false
    if not isAuthority and not isQuorumVerified then
        GLF:Debug("PolicyManager: Rejected unverified POLICY from non-officer " .. tostring(sender))
        return false, "unauthorized"
    end

    local gdb = GLF:GetGuildDB()
    if not gdb then return false, "no_db" end

    local current = self:GetPolicy()
    local curRev = math.floor(tonumber(current.rev) or 0)
    if incoming.rev < curRev then
        return false, "stale_rev"
    end
    if incoming.rev == curRev and incoming.hash == current.hash then
        return false, "identical"
    end
    -- Same rev with different hash: only accept from GM/Officer (tie-break)
    if incoming.rev == curRev and not isAuthority then
        return false, "rev_conflict"
    end

    gdb.policy = incoming
    if gdb.syncState then
        gdb.syncState.policyRev = incoming.rev
    end
    GLF:Emit("GLF_POLICY_UPDATED", incoming.rev, incoming.hash)
    GLF:Debug(string.format("PolicyManager: Applied POLICY rev=%d hash=%s from %s (auth=%s, quorum=%s)",
        incoming.rev, incoming.hash, tostring(sender), tostring(isAuthority), tostring(isQuorumVerified)))
    return true, nil
end

-- Local GM/Officer mutation helper (ready for the Sunset GM/Officer UI)
function PolicyManager:CommitLocalPolicy(rankMasks, userAllow, userDeny)
    if not self:CanLocalPlayerEditPolicy() then
        return false, "unauthorized"
    end
    local gdb = GLF:GetGuildDB()
    if not gdb then return false, "no_db" end

    local cur = self:GetPolicy()
    local nextRev = math.max(1, math.floor(tonumber(cur.rev) or 0) + 1)
    local nextPol = {
        rev = nextRev,
        updatedAt = (GetServerTime and GetServerTime()) or time(),
        updatedBy = (GLF.GetPlayerShortName and GLF:GetPlayerShortName()) or "Unknown",
        hash = "",
        rankMasks = rankMasks or {},
        userAllow = userAllow or {},
        userDeny = userDeny or {},
    }
    nextPol.hash = self:ComputeHash(nextPol)
    gdb.policy = nextPol
    if gdb.syncState then
        gdb.syncState.policyRev = nextRev
    end
    GLF:Emit("GLF_POLICY_UPDATED", nextRev, nextPol.hash)

    if GLF.SyncEngine and GLF.SyncEngine.BroadcastPolicy then
        GLF.SyncEngine:BroadcastPolicy("GUILD")
    end
    return true, nextPol
end

-- Helper to toggle a single bit on a mask (for future UI & tests)
function PolicyManager:SetBit(mask, permKey, enabled)
    local bitVal = self.PERMS[permKey]
    mask = math.floor(tonumber(mask) or 0)
    if not bitVal then return mask end
    if enabled then
        return bor(mask, bitVal)
    else
        return bclear(mask, bitVal)
    end
end
