-- Guild Ledger: Forever - Modules/Travel/NavEngine.lua
-- On-Demand Navmesh Coordinator & Polestar Symbiosis Bridge
-- Hooks Polestar_NavEngine if Polestar is active (0 MB extra RAM), or loads GuildLedger_Nav on demand

local ADDON_NAME, GLF = ...
local NavEngine = {}
GLF.Modules = GLF.Modules or {}
GLF.Modules.NavEngine = NavEngine

NavEngine.provider = nil
NavEngine.hasMesh = false

local function IsAddOnLoadedSafe(name)
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        return C_AddOns.IsAddOnLoaded(name)
    end
    if IsAddOnLoaded then
        return IsAddOnLoaded(name)
    end
    return false
end

local function LoadAddOnSafe(name)
    if InCombatLockdown and InCombatLockdown() then
        return false, "COMBAT"
    end
    if IsAddOnLoadedSafe(name) then
        return true
    end
    local loadFn = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
    if not loadFn then return false, "NO_LOADER" end
    local ok, loaded, reason = pcall(loadFn, name)
    if ok and loaded then
        return true
    end
    return false, reason
end

local function DetectProvider()
    -- 1. If Polestar is running, stay 100% hands-off from Polestar's internal navmesh engine
    -- (MultimodalRouter delegates via the official public Polestar.Nav.API.Navigate instead!)
    if _G.Polestar then
        NavEngine.provider = "Polestar"
        NavEngine.hasMesh = false
        return false
    end

    -- 2. Standalone GLF Navmesh
    NavEngine.provider = "GLF"
    if _G.GLF_NavEngine and type(_G.GLF_NavEngine.Find) == "function" then
        NavEngine.hasMesh = true
        return true
    end
    return false
end

function NavEngine:EnsureMeshForMap(inst)
    DetectProvider()

    if self.provider == "Polestar" then
        -- Never touch or load Polestar_Nav internals from Guild Ledger
        return false
    end

    -- Standalone mode: load GuildLedger_Nav core on-demand first
    if not _G.GLF_NavEngine then
        local ok = LoadAddOnSafe("GuildLedger_Nav")
        if not ok or not _G.GLF_NavEngine then
            return false
        end
    end

    -- Load continent part on-demand (0 = Eastern Kingdoms, 1 = Kalimdor)
    local partAddon = nil
    if inst == 0 then
        partAddon = "GuildLedger_Nav_EK"
    elseif inst == 1 then
        partAddon = "GuildLedger_Nav_Kalimdor"
    end

    if partAddon and not IsAddOnLoadedSafe(partAddon) then
        -- Temporarily alias PolestarPathData -> GLF_PathData while loading binary part files
        -- so GuildLedger_Nav never collides with Polestar's own PolestarPathData global.
        _G.GLF_PathData = _G.GLF_PathData or {}
        local savedPS = _G.PolestarPathData
        _G.PolestarPathData = _G.GLF_PathData
        local loaded = LoadAddOnSafe(partAddon)
        _G.PolestarPathData = savedPS
        if loaded and GLF and GLF.Debug then
            GLF:Debug(string.format("NavEngine: %s betöltve on-demand.", partAddon))
        end
    end

    self.hasMesh = (_G.GLF_NavEngine ~= nil)
    return self.hasMesh
end

function NavEngine:GetEngine(map)
    if _G.Polestar then return nil end
    self:EnsureMeshForMap(map)
    return _G.GLF_NavEngine
end

function NavEngine:Cancel(job)
    if not job or _G.Polestar then return end
    local engine = _G.GLF_NavEngine
    if engine and engine.Cancel then
        pcall(engine.Cancel, job)
    end
end

function NavEngine:Rush(on)
    if _G.Polestar then return end
    local engine = _G.GLF_NavEngine
    if engine and engine.Rush then
        pcall(engine.Rush, on and true or false)
    end
end

function NavEngine:PrefetchCurrentTile()
    if _G.Polestar then return end -- Polestar manages its own prefetch
    if InCombatLockdown and InCombatLockdown() then return end
    if not UnitPosition then return end
    local ok, x, y, _, inst = pcall(UnitPosition, "player")
    if not ok or not x or not y or (inst ~= 0 and inst ~= 1) then return end

    local engine = self:GetEngine(inst)
    if engine and engine.Prefetch then
        pcall(engine.Prefetch, inst, x, y)
    end
end

function NavEngine:FindCoarse(map, from, to, callback, opts)
    local engine = self:GetEngine(map)
    if engine and engine.FindCoarse then
        local ok, job = pcall(engine.FindCoarse, map, from, to, callback, opts)
        if ok then return job end
    end
    return nil
end

function NavEngine:FindPath(map, from, to, callback, opts)
    local engine = self:GetEngine(map)
    if engine and engine.Find then
        local ok, job = pcall(engine.Find, map, from, to, callback, opts)
        if ok then return job end
    end

    -- Fallback: Straight-line distance if navmesh addon is not installed
    if callback and type(callback) == "function" then
        local fx, fy, fz = from[1] or from.x, from[2] or from.y, from[3] or from.z or 0
        local tx, ty, tz = to[1] or to.x, to[2] or to.y, to[3] or to.z or 0
        local dist = math.sqrt((fx - tx)^2 + (fy - ty)^2 + (fz - tz)^2)
        callback({ from, to, distance = dist, isEstimate = true }, dist)
    end
    return nil
end

function NavEngine:GetDistance(map, from, to)
    local fx = from[1] or from.x or 0
    local fy = from[2] or from.y or 0
    local tx = to[1] or to.x or 0
    local ty = to[2] or to.y or 0
    return math.sqrt((fx - tx)^2 + (fy - ty)^2)
end

-- Initialize provider detection on load
DetectProvider()

-- Background tile prefetch on login / continent change (Polestar-style):
-- When Polestar is NOT active, gently preloads and decodes the player's current tile
-- out of combat so the very first waypoint search is instant!
local prefetchFrame = CreateFrame("Frame")
prefetchFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
prefetchFrame:SetScript("OnEvent", function()
    if _G.Polestar then return end
    C_Timer.After(3.0, function()
        NavEngine:PrefetchCurrentTile()
    end)
end)
