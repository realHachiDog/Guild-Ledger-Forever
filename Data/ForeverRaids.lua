-- ============================================================================
-- Guild Ledger: Forever - Data/ForeverRaids.lua
-- WoW: Forever Raid Metadata, Boss Counts, Weekly Lockouts & Attunements
-- ============================================================================

local _, GLF = ...

-- WoW: Forever Opening Raid Tier (Unlocks Dec 9, 2026 - Weekly 7-day Reset)
GLF.Data.Raids = {
    {
        key = "BARROW_DEEPS",
        name = "Barrow Deeps",
        shortName = "Barrow (10)",
        size = 10,
        bossCount = 8,
        resetDays = 7,
        zone = "Mount Hyjal / Winterspring",
        requiresAttunement = false,
        attunementItemID = nil,
        attunementName = "None (Open Entry at Level 60)",
        aliases = { "Barrow Deeps", "The Barrow Deeps" },
    },
    {
        key = "HYJAL_SUMMIT",
        name = "Hyjal Summit",
        shortName = "Hyjal (20)",
        size = 20,
        bossCount = 13,
        resetDays = 7,
        zone = "Mount Hyjal",
        requiresAttunement = false,
        attunementItemID = nil,
        attunementName = "None (Open Entry at Level 60)",
        aliases = { "Hyjal Summit", "Mount Hyjal", "Nordrassil" },
    },
    {
        key = "ONYXIAS_LAIR",
        name = "Onyxia's Lair",
        shortName = "Onyxia (40)",
        size = 40,
        bossCount = 1,
        resetDays = 7,
        zone = "Dustwallow Marsh",
        requiresAttunement = true,
        attunementItemID = 16309, -- Drakefire Amulet
        attunementQuestIDs = { 6502, 6602 }, -- Alliance & Horde completion quests
        attunementName = "Drakefire Amulet",
        aliases = { "Onyxia's Lair", "Onyxia" },
    },
}

GLF.Data.RaidByKey = {}
for _, r in ipairs(GLF.Data.Raids) do
    GLF.Data.RaidByKey[r.key] = r
end

function GLF:MatchRaidByName(instanceName)
    if not instanceName then return nil end
    local lower = string.lower(instanceName)
    for _, raid in ipairs(self.Data.Raids) do
        if string.lower(raid.name) == lower then
            return raid
        end
        for _, alias in ipairs(raid.aliases) do
            if string.find(lower, string.lower(alias), 1, true) then
                return raid
            end
        end
    end
    return nil
end
