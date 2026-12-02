-- ============================================================================
-- Guild Ledger: Forever - Data/ForeverAchievements.lua
-- Complete Guild Achievement Catalog, XP Tables, Tier Shields & Milestones
-- ============================================================================

local _, GLF = ...
GLF.Data = GLF.Data or {}

-- ============================================================================
-- Guild Leveling Curve & Tier Definitions (Levels 1 to 60)
-- 60 is Max Level. Requires ~78-80% of total achievement XP to max out.
-- ============================================================================
GLF.Data.MAX_GUILD_LEVEL = 60

-- Tier Milestones & Crests
GLF.Data.GUILD_TIERS = {
    { tier = 1, minLevel = 1,  maxLevel = 9,  title = "Novice Fellowship", shield = "Interface\\Icons\\INV_Shield_05",    badgeCoord = { 0, 1, 0, 1 }, color = "A0AEC0" },
    { tier = 2, minLevel = 10, maxLevel = 19, title = "Established Guild", shield = "Interface\\Icons\\INV_Shield_08",    badgeCoord = { 0, 1, 0, 1 }, color = "CD7F32" },
    { tier = 3, minLevel = 20, maxLevel = 29, title = "Rising Power",      shield = "Interface\\Icons\\INV_Shield_04",    badgeCoord = { 0, 1, 0, 1 }, color = "C0C0C0" },
    { tier = 4, minLevel = 30, maxLevel = 39, title = "Renowned Alliance", shield = "Interface\\Icons\\INV_Shield_09",    badgeCoord = { 0, 1, 0, 1 }, color = "48BB78" },
    { tier = 5, minLevel = 40, maxLevel = 49, title = "Exalted Legion",    shield = "Interface\\Icons\\INV_Shield_10",    badgeCoord = { 0, 1, 0, 1 }, color = "4299E1" },
    { tier = 6, minLevel = 50, maxLevel = 60, title = "Legendary Vanguard",shield = "Interface\\Icons\\INV_Shield_13",    badgeCoord = { 0, 1, 0, 1 }, color = "FFD700" },
}

function GLF.Data.GetTierForLevel(level)
    level = math.max(1, math.min(GLF.Data.MAX_GUILD_LEVEL, tonumber(level) or 1))
    for _, t in ipairs(GLF.Data.GUILD_TIERS) do
        if level >= t.minLevel and level <= t.maxLevel then
            return t
        end
    end
    return GLF.Data.GUILD_TIERS[1]
end

-- Smooth progressive XP curve: level 1->2 is 800 XP, scaling up smoothly to ~4,200 XP at lvl 59->60.
-- Cumulative total XP for Level 60 is exactly ~142,000 XP.
function GLF.Data.GetXPRequiredForLevel(level)
    if level < 1 then return 0 end
    if level >= GLF.Data.MAX_GUILD_LEVEL then return 0 end
    -- Progressive formula: 800 + (level * 60)
    return math.floor(800 + (level * 58))
end

local cumulativeXPTable = nil
local function BuildCumulativeXPTable()
    cumulativeXPTable = { [1] = 0 }
    local total = 0
    for lvl = 1, GLF.Data.MAX_GUILD_LEVEL - 1 do
        total = total + GLF.Data.GetXPRequiredForLevel(lvl)
        cumulativeXPTable[lvl + 1] = total
    end
end

function GLF.Data.GetTotalXPForLevel(level)
    if not cumulativeXPTable then BuildCumulativeXPTable() end
    level = math.max(1, math.min(GLF.Data.MAX_GUILD_LEVEL, level))
    return cumulativeXPTable[level] or 0
end

-- Calculates current Level, progress within current level, and XP needed for next level
function GLF.Data.CalculateGuildLevel(totalXP)
    if not cumulativeXPTable then BuildCumulativeXPTable() end
    totalXP = math.max(0, tonumber(totalXP) or 0)

    local maxTotal = cumulativeXPTable[GLF.Data.MAX_GUILD_LEVEL] or 142000
    if totalXP >= maxTotal then
        return GLF.Data.MAX_GUILD_LEVEL, 0, 0, 1.0, maxTotal
    end

    for lvl = 1, GLF.Data.MAX_GUILD_LEVEL - 1 do
        local startXP = cumulativeXPTable[lvl]
        local nextXP = cumulativeXPTable[lvl + 1]
        if totalXP >= startXP and totalXP < nextXP then
            local inLevel = totalXP - startXP
            local needed = nextXP - startXP
            local pct = (needed > 0) and (inLevel / needed) or 0
            return lvl, inLevel, needed, pct, totalXP
        end
    end
    return 1, 0, GLF.Data.GetXPRequiredForLevel(1), 0.0, totalXP
end

-- ============================================================================
-- Achievement Categories
-- ============================================================================
GLF.Data.ACHIEVEMENT_CATEGORIES = {
    { key = "ALL",               name = "All",               icon = "Interface\\Icons\\Spell_Holy_ChampionsGrace" },
    { key = "CLASSIC_DUNGEONS",  name = "Classic Dungeons",  icon = "Interface\\Icons\\INV_Misc_Key_03" },
    { key = "FOREVER_DUNGEONS",  name = "Forever Dungeons",  icon = "Interface\\Icons\\INV_Misc_Key_14" },
    { key = "CHALLENGES",        name = "Challenges",        icon = "Interface\\Icons\\Spell_Holy_ChampionsBond" },
    { key = "RAIDS",             name = "Raids",             icon = "Interface\\Icons\\INV_Misc_Head_Dragon_01" },
    { key = "TREASURY",          name = "Treasury",          icon = "Interface\\Icons\\INV_Misc_Coin_02" },
    { key = "PROFESSIONS",       name = "Professions",       icon = "Interface\\Icons\\Trade_BlackSmithing" },
    { key = "COMMUNITY",         name = "Roster & Levels",   icon = "Interface\\Icons\\INV_Misc_GroupLooking" },
    { key = "PVP",               name = "PvP Battlegrounds", icon = "Interface\\Icons\\INV_BannerPVP_02" },
}

-- ============================================================================
-- Complete Master Achievement Registry (~65 achievements, ~180,000 Total XP)
-- ============================================================================
GLF.Data.Achievements = {
    -- ------------------------------------------------------------------------
    -- Category 1: Classic Dungeons (First Guild Clears)
    -- ------------------------------------------------------------------------
    {
        id = "ACH_D_RFC",
        category = "CLASSIC_DUNGEONS",
        title = "Ragefire Chasm: Guild Run",
        description = "Defeat Taragaman the Hungerer in Ragefire Chasm with a guild group.",
        xp = 500,
        icon = "Interface\\Icons\\Spell_Fire_Fire",
        dungeonKey = "RFC",
        type = "DUNGEON_KILL",
        bossNames = { "Taragaman the Hungerer", "Taragaman" },
    },
    {
        id = "ACH_D_DM",
        category = "CLASSIC_DUNGEONS",
        title = "The Deadmines: Guild Run",
        description = "Defeat Edwin VanCleef in The Deadmines with a guild group.",
        xp = 500,
        icon = "Interface\\Icons\\INV_Weapon_ShortBlade_05",
        dungeonKey = "DM",
        type = "DUNGEON_KILL",
        bossNames = { "Edwin VanCleef", "VanCleef" },
    },
    {
        id = "ACH_D_WC",
        category = "CLASSIC_DUNGEONS",
        title = "Wailing Caverns: Guild Run",
        description = "Awaken Naralex and defeat Mutanus the Devourer in Wailing Caverns with a guild group.",
        xp = 500,
        icon = "Interface\\Icons\\Spell_Nature_NullifyPoison",
        dungeonKey = "WC",
        type = "DUNGEON_KILL",
        bossNames = { "Mutanus the Devourer", "Mutanus" },
    },
    {
        id = "ACH_D_SFK",
        category = "CLASSIC_DUNGEONS",
        title = "Shadowfang Keep: Guild Run",
        description = "Defeat Archmage Arugal in Shadowfang Keep with a guild group.",
        xp = 500,
        icon = "Interface\\Icons\\Spell_Shadow_GatherShadows",
        dungeonKey = "SFK",
        type = "DUNGEON_KILL",
        bossNames = { "Archmage Arugal", "Arugal" },
    },
    {
        id = "ACH_D_BFD",
        category = "CLASSIC_DUNGEONS",
        title = "Blackfathom Deeps: Guild Run",
        description = "Defeat Aku'mai in Blackfathom Deeps with a guild group.",
        xp = 500,
        icon = "Interface\\Icons\\Spell_Shadow_DemonBreath",
        dungeonKey = "BFD",
        type = "DUNGEON_KILL",
        bossNames = { "Aku'mai", "Akumai" },
    },
    {
        id = "ACH_D_STOCK",
        category = "CLASSIC_DUNGEONS",
        title = "The Stockade: Guild Run",
        description = "Defeat Bazil Thredd in The Stockade with a guild group.",
        xp = 500,
        icon = "Interface\\Icons\\INV_Misc_Key_01",
        dungeonKey = "STOCK",
        type = "DUNGEON_KILL",
        bossNames = { "Bazil Thredd" },
    },
    {
        id = "ACH_D_GNOM",
        category = "CLASSIC_DUNGEONS",
        title = "Gnomeregan: Guild Run",
        description = "Defeat Mekgineer Thermaplugg in Gnomeregan with a guild group.",
        xp = 1000,
        icon = "Interface\\Icons\\INV_Gizmo_02",
        dungeonKey = "GNOM",
        type = "DUNGEON_KILL",
        bossNames = { "Mekgineer Thermaplugg", "Thermaplugg" },
    },
    {
        id = "ACH_D_RFK",
        category = "CLASSIC_DUNGEONS",
        title = "Razorfen Kraul: Guild Run",
        description = "Defeat Charlga Razorflank in Razorfen Kraul with a guild group.",
        xp = 1000,
        icon = "Interface\\Icons\\INV_Misc_Bone_04",
        dungeonKey = "RFK",
        type = "DUNGEON_KILL",
        bossNames = { "Charlga Razorflank" },
    },
    {
        id = "ACH_D_SM_GY",
        category = "CLASSIC_DUNGEONS",
        title = "Scarlet Monastery: Graveyard",
        description = "Defeat Bloodmage Thalnos in the Graveyard wing with a guild group.",
        xp = 1000,
        icon = "Interface\\Icons\\Spell_Shadow_Haunting",
        dungeonKey = "SM_GY",
        type = "DUNGEON_KILL",
        bossNames = { "Bloodmage Thalnos", "Thalnos" },
    },
    {
        id = "ACH_D_SM_LIB",
        category = "CLASSIC_DUNGEONS",
        title = "Scarlet Monastery: Library",
        description = "Defeat Arcanist Doan in the Library wing with a guild group.",
        xp = 1000,
        icon = "Interface\\Icons\\INV_Misc_Book_09",
        dungeonKey = "SM_LIB",
        type = "DUNGEON_KILL",
        bossNames = { "Arcanist Doan", "Doan" },
    },
    {
        id = "ACH_D_SM_ARM",
        category = "CLASSIC_DUNGEONS",
        title = "Scarlet Monastery: Armory",
        description = "Defeat Herod in the Armory wing with a guild group.",
        xp = 1000,
        icon = "Interface\\Icons\\INV_Shoulder_02",
        dungeonKey = "SM_ARM",
        type = "DUNGEON_KILL",
        bossNames = { "Herod" },
    },
    {
        id = "ACH_D_SM_CAT",
        category = "CLASSIC_DUNGEONS",
        title = "Scarlet Monastery: Cathedral",
        description = "Defeat High Inquisitor Whitemane and Mograine with a guild group.",
        xp = 1000,
        icon = "Interface\\Icons\\Spell_Holy_Resurrection",
        dungeonKey = "SM_CAT",
        type = "DUNGEON_KILL",
        bossNames = { "High Inquisitor Whitemane", "Whitemane", "Scarlet Commander Mograine" },
    },
    {
        id = "ACH_D_RFD",
        category = "CLASSIC_DUNGEONS",
        title = "Razorfen Downs: Guild Run",
        description = "Defeat Amnennar the Coldbringer in Razorfen Downs with a guild group.",
        xp = 1000,
        icon = "Interface\\Icons\\Spell_Frost_Glacier",
        dungeonKey = "RFD",
        type = "DUNGEON_KILL",
        bossNames = { "Amnennar the Coldbringer", "Amnennar" },
    },
    {
        id = "ACH_D_ULD",
        category = "CLASSIC_DUNGEONS",
        title = "Uldaman: Guild Run",
        description = "Defeat Archaedas in Uldaman with a guild group.",
        xp = 1000,
        icon = "Interface\\Icons\\INV_Misc_StoneTablet_01",
        dungeonKey = "ULD",
        type = "DUNGEON_KILL",
        bossNames = { "Archaedas" },
    },
    {
        id = "ACH_D_ZF",
        category = "CLASSIC_DUNGEONS",
        title = "Zul'Farrak: Guild Run",
        description = "Defeat Chief Ukorz Sandscalp in Zul'Farrak with a guild group.",
        xp = 1000,
        icon = "Interface\\Icons\\INV_Weapon_Halberd_04",
        dungeonKey = "ZF",
        type = "DUNGEON_KILL",
        bossNames = { "Chief Ukorz Sandscalp", "Chief Ukorz" },
    },
    {
        id = "ACH_D_MAUR",
        category = "CLASSIC_DUNGEONS",
        title = "Maraudon: Guild Run",
        description = "Defeat Princess Theradras in Maraudon with a guild group.",
        xp = 1500,
        icon = "Interface\\Icons\\Spell_Nature_Earthquake",
        dungeonKey = "MAUR",
        type = "DUNGEON_KILL",
        bossNames = { "Princess Theradras", "Theradras" },
    },
    {
        id = "ACH_D_ST",
        category = "CLASSIC_DUNGEONS",
        title = "Temple of Atal'Hakkar: Guild Run",
        description = "Defeat the Shade of Eranikus in the Sunken Temple with a guild group.",
        xp = 1500,
        icon = "Interface\\Icons\\INV_Misc_Head_Dragon_Green",
        dungeonKey = "ST",
        type = "DUNGEON_KILL",
        bossNames = { "Shade of Eranikus", "Eranikus" },
    },
    {
        id = "ACH_D_BRD",
        category = "CLASSIC_DUNGEONS",
        title = "Blackrock Depths: Guild Run",
        description = "Defeat Emperor Dagran Thaurissan in Blackrock Depths with a guild group.",
        xp = 2500,
        icon = "Interface\\Icons\\INV_Crown_01",
        dungeonKey = "BRD",
        type = "DUNGEON_KILL",
        bossNames = { "Emperor Dagran Thaurissan", "Emperor Thaurissan" },
    },
    {
        id = "ACH_D_LBRS",
        category = "CLASSIC_DUNGEONS",
        title = "Lower Blackrock Spire: Guild Run",
        description = "Defeat Overlord Wyrmthalak in Lower Blackrock Spire with a guild group.",
        xp = 2500,
        icon = "Interface\\Icons\\INV_Axe_09",
        dungeonKey = "LBRS",
        type = "DUNGEON_KILL",
        bossNames = { "Overlord Wyrmthalak", "Wyrmthalak" },
    },
    {
        id = "ACH_D_DM_E",
        category = "CLASSIC_DUNGEONS",
        title = "Dire Maul East: Guild Run",
        description = "Defeat Alzzin the Wildshaper in Dire Maul East with a guild group.",
        xp = 2000,
        icon = "Interface\\Icons\\Ability_Hunter_BeastWithin",
        dungeonKey = "DM_E",
        type = "DUNGEON_KILL",
        bossNames = { "Alzzin the Wildshaper", "Alzzin" },
    },
    {
        id = "ACH_D_DM_W",
        category = "CLASSIC_DUNGEONS",
        title = "Dire Maul West: Guild Run",
        description = "Defeat Prince Tortheldrin in Dire Maul West with a guild group.",
        xp = 2000,
        icon = "Interface\\Icons\\Spell_Arcane_ArcaneTorrent",
        dungeonKey = "DM_W",
        type = "DUNGEON_KILL",
        bossNames = { "Prince Tortheldrin", "Tortheldrin" },
    },
    {
        id = "ACH_D_DM_N",
        category = "CLASSIC_DUNGEONS",
        title = "Dire Maul North: Tribute Run",
        description = "Become King of the Gordok in Dire Maul North with a guild group.",
        xp = 2500,
        icon = "Interface\\Icons\\INV_Crown_02",
        dungeonKey = "DM_N",
        type = "DUNGEON_KILL",
        bossNames = { "King Gordok" },
    },
    {
        id = "ACH_D_STRAT",
        category = "CLASSIC_DUNGEONS",
        title = "Stratholme: Guild Run",
        description = "Defeat Baron Rivendare and Balnazzar in Stratholme with a guild group.",
        xp = 2500,
        icon = "Interface\\Icons\\Spell_Shadow_DeathPact",
        dungeonKey = "STRAT",
        type = "DUNGEON_KILL",
        bossNames = { "Baron Rivendare", "Rivendare", "Balnazzar" },
    },
    {
        id = "ACH_D_SCHOLO",
        category = "CLASSIC_DUNGEONS",
        title = "Scholomance: Guild Run",
        description = "Defeat Darkmaster Gandling in Scholomance with a guild group.",
        xp = 2500,
        icon = "Interface\\Icons\\Spell_Shadow_SoulLeech_3",
        dungeonKey = "SCHOLO",
        type = "DUNGEON_KILL",
        bossNames = { "Darkmaster Gandling", "Gandling" },
    },
    {
        id = "ACH_D_UBRS",
        category = "CLASSIC_DUNGEONS",
        title = "Upper Blackrock Spire (10-man)",
        description = "Defeat General Drakkisath in Upper Blackrock Spire with a guild group.",
        xp = 3500,
        icon = "Interface\\Icons\\INV_Misc_Head_Dragon_Black",
        dungeonKey = "UBRS",
        type = "DUNGEON_KILL",
        bossNames = { "General Drakkisath", "Drakkisath" },
    },

    -- ------------------------------------------------------------------------
    -- Category 2: WoW: Forever Official Dungeons (New Leveling & Endgame)
    -- ------------------------------------------------------------------------
    {
        id = "ACH_FD_HOT",
        category = "FOREVER_DUNGEONS",
        title = "Hall of Thanes: Guild Run",
        description = "Clear Hall of Thanes (Lv 13-18) in Ironforge with a guild group.",
        xp = 1000,
        icon = "Interface\\Icons\\INV_Hammer_17",
        dungeonKey = "HOT",
        type = "DUNGEON_KILL",
        bossNames = { "Faldrim Anvilmar", "Faldrim", "Durgen Dirgehammer", "Magmatus", "Plunder" },
    },
    {
        id = "ACH_FD_ROL",
        category = "FOREVER_DUNGEONS",
        title = "Ruins of Lordaeron: Guild Run",
        description = "Clear Ruins of Lordaeron (Lv 15-20) in Tirisfal with a guild group.",
        xp = 1000,
        icon = "Interface\\Icons\\Spell_Shadow_Twilight",
        dungeonKey = "ROL",
        type = "DUNGEON_KILL",
        bossNames = { "The Baron", "Baron", "Viktor the Vile", "Rath'Mael", "Rathmael", "Bjork", "Witherfang", "The Abandoned", "Stone Watcher" },
    },
    {
        id = "ACH_FD_EXS",
        category = "FOREVER_DUNGEONS",
        title = "Excavation Site: Guild Run",
        description = "Clear Excavation Site (Lv 24-29) in Wetlands with a guild group.",
        xp = 1000,
        icon = "Interface\\Icons\\INV_Pick_02",
        dungeonKey = "EXS",
        type = "DUNGEON_KILL",
        bossNames = { "Relic Guardian", "Saltspine", "Shadetooth", "Ironband" },
    },
    {
        id = "ACH_FD_COD",
        category = "FOREVER_DUNGEONS",
        title = "City of Dalaran: Guild Run",
        description = "Clear City of Dalaran (Lv 28-33) in Alterac with a guild group.",
        xp = 1500,
        icon = "Interface\\Icons\\Spell_Arcane_PortalDalaran",
        dungeonKey = "COD",
        type = "DUNGEON_KILL",
        bossNames = { "Shade of the Archmage", "Archmage", "Atrexis the Grave Knight", "Atrexis", "Lyn the Ignored", "Arcane Anomaly", "Unstable Sentinel" },
    },
    {
        id = "ACH_FD_TDC",
        category = "FOREVER_DUNGEONS",
        title = "The Drowned City: Guild Run",
        description = "Clear The Drowned City (Lv 35-40) in Stranglethorn with a guild group.",
        xp = 1500,
        icon = "Interface\\Icons\\Spell_Frost_SummonWaterElemental",
        dungeonKey = "TDC",
        type = "DUNGEON_KILL",
        bossNames = { "Var'Taka", "Vartaka", "Min'loth the Serpent", "Min'loth", "Minloth", "Deathless Marrow", "Primeval Elemental", "Umbra" },
    },
    {
        id = "ACH_FD_KDS",
        category = "FOREVER_DUNGEONS",
        title = "Krol'dok Stronghold: Guild Run",
        description = "Clear Krol'dok Stronghold (Lv 40-45) in The Riverglades with a guild group.",
        xp = 1500,
        icon = "Interface\\Icons\\INV_Axe_04",
        dungeonKey = "KDS",
        type = "DUNGEON_KILL",
        bossNames = { "Gul'gash", "Gulgash", "Mosh'gra", "Moshgra", "Kargra the Blind", "Scaldaron", "Mad Marrius", "Twilight Forgemaster" },
    },
    {
        id = "ACH_FD_AIP",
        category = "FOREVER_DUNGEONS",
        title = "Alcaz Island Prison: Guild Run",
        description = "Infiltrate and clear Alcaz Island Prison (Lv 48-53) in Dustwallow with a guild group.",
        xp = 2000,
        icon = "Interface\\Icons\\INV_Misc_Key_06",
        dungeonKey = "AIP",
        type = "DUNGEON_KILL",
        bossNames = { "Overseer Wrex", "Wrex", "Katerina the Cleaner", "The Questioner", "Blazeroar", "Tidemistress Ca'zass", "Strashaz Enchantress" },
    },
    {
        id = "ACH_FD_BMH",
        category = "FOREVER_DUNGEONS",
        title = "Blackmaw Hold: Guild Run",
        description = "Clear Blackmaw Hold (Lv 55-60) in Azshara with a guild group.",
        xp = 2500,
        icon = "Interface\\Icons\\Ability_Druid_Rake",
        dungeonKey = "BMH",
        type = "DUNGEON_KILL",
        bossNames = { "Bonesnout the Unbroken", "Bonesnout", "Elder Shaman Bloodmane", "Bloodmane", "Impaan the Imprisoner", "Varrox Bleakhoof", "Tunnelweb Matriarch", "Withermaw" },
    },
    {
        id = "ACH_FD_SHT",
        category = "FOREVER_DUNGEONS",
        title = "Shaper's Terrace: Guild Run",
        description = "Clear Shaper's Terrace (Lv 58-60) in Un'Goro Crater with a guild group.",
        xp = 2500,
        icon = "Interface\\Icons\\Spell_Holy_Dizzy",
        dungeonKey = "SHT",
        type = "DUNGEON_KILL",
        bossNames = { "The Prime Shaper", "Prime Shaper", "Titan Shaper", "Shaper Guardian" },
    },

    -- ------------------------------------------------------------------------
    -- Category 3: Dungeon Challenges & Milestones (Tiered)
    -- ------------------------------------------------------------------------
    {
        id = "ACH_DUN_KILL_1",
        category = "CHALLENGES",
        title = "Dungeon Delvers I",
        description = "Defeat 25 dungeon bosses with a guild party.",
        xp = 1000,
        icon = "Interface\\Icons\\Spell_Holy_ChampionsGrace",
        type = "BOSS_COUNTER",
        targetValue = 25,
        counterKey = "dungeonBossKills",
    },
    {
        id = "ACH_DUN_KILL_2",
        category = "CHALLENGES",
        title = "Dungeon Delvers II",
        description = "Defeat 100 dungeon bosses with a guild party.",
        xp = 2500,
        icon = "Interface\\Icons\\Spell_Holy_ChampionsGrace",
        type = "BOSS_COUNTER",
        targetValue = 100,
        counterKey = "dungeonBossKills",
    },
    {
        id = "ACH_DUN_KILL_3",
        category = "CHALLENGES",
        title = "Dungeon Delvers III",
        description = "Defeat 500 dungeon bosses with a guild party.",
        xp = 5000,
        icon = "Interface\\Icons\\Spell_Holy_ChampionsGrace",
        type = "BOSS_COUNTER",
        targetValue = 500,
        counterKey = "dungeonBossKills",
    },
    {
        id = "ACH_DUN_KILL_4",
        category = "CHALLENGES",
        title = "Dungeon Delvers IV",
        description = "Defeat 1,500 dungeon bosses with a guild party.",
        xp = 10000,
        icon = "Interface\\Icons\\Spell_Holy_ChampionsGrace",
        type = "BOSS_COUNTER",
        targetValue = 1500,
        counterKey = "dungeonBossKills",
    },
    {
        id = "ACH_DUN_MASTER",
        category = "CHALLENGES",
        title = "Classic Dungeon Master",
        description = "Complete all classic 5-man dungeon runs as a guild.",
        xp = 5000,
        icon = "Interface\\Icons\\INV_Misc_Key_03",
        type = "META",
        requiredAchIds = {
            "ACH_D_RFC", "ACH_D_DM", "ACH_D_WC", "ACH_D_SFK", "ACH_D_BFD",
            "ACH_D_STOCK", "ACH_D_GNOM", "ACH_D_RFK", "ACH_D_SM_CAT", "ACH_D_RFD",
            "ACH_D_ULD", "ACH_D_ZF", "ACH_D_MAUR", "ACH_D_ST", "ACH_D_BRD",
            "ACH_D_LBRS", "ACH_D_STRAT", "ACH_D_SCHOLO", "ACH_D_UBRS"
        },
    },
    {
        id = "ACH_FDUN_MASTER",
        category = "CHALLENGES",
        title = "Forever Trailblazer",
        description = "Complete all 9 official WoW: Forever custom dungeon runs as a guild.",
        xp = 5000,
        icon = "Interface\\Icons\\INV_Misc_Key_14",
        type = "META",
        requiredAchIds = {
            "ACH_FD_HOT", "ACH_FD_ROL", "ACH_FD_EXS", "ACH_FD_COD",
            "ACH_FD_TDC", "ACH_FD_KDS", "ACH_FD_AIP", "ACH_FD_BMH", "ACH_FD_SHT"
        },
    },

    -- ------------------------------------------------------------------------
    -- Category 4: Raids (Opening in December on WoW: Forever)
    -- ------------------------------------------------------------------------
    {
        id = "ACH_R_BARROW",
        category = "RAIDS",
        title = "Barrow Deeps (10-man)",
        description = "Clear the Barrow Deeps raid with a guild team.",
        xp = 5000,
        icon = "Interface\\Icons\\Spell_Nature_Tranquility",
        type = "DUNGEON_KILL",
        bossNames = { "Keeper of Barrow Deeps", "Barrow Master", "Arch Druid of the Deeps" },
    },
    {
        id = "ACH_R_HYJAL",
        category = "RAIDS",
        title = "Hyjal Summit (20-man)",
        description = "Defeat the horrors threatening Mount Hyjal with a guild raid team.",
        xp = 5000,
        icon = "Interface\\Icons\\Spell_Fire_ElementalDevastation",
        type = "DUNGEON_KILL",
        bossNames = { "Archimonde", "Anetheron", "Azgalor", "Kaz'rogal" },
    },
    {
        id = "ACH_R_ONYXIA",
        category = "RAIDS",
        title = "Onyxia's Lair (40-man)",
        description = "Defeat Onyxia in her lair with a guild raid team.",
        xp = 7500,
        icon = "Interface\\Icons\\INV_Misc_Head_Dragon_01",
        type = "DUNGEON_KILL",
        bossNames = { "Onyxia" },
    },
    {
        id = "ACH_R_MC",
        category = "RAIDS",
        title = "Molten Core (40-man)",
        description = "Defeat Ragnaros the Firelord with a guild raid team.",
        xp = 7500,
        icon = "Interface\\Icons\\Spell_Fire_Immolation",
        type = "DUNGEON_KILL",
        bossNames = { "Ragnaros" },
    },
    {
        id = "ACH_R_BWL",
        category = "RAIDS",
        title = "Blackwing Lair (40-man)",
        description = "Defeat Nefarian in Blackwing Lair with a guild raid team.",
        xp = 10000,
        icon = "Interface\\Icons\\INV_Misc_Head_Dragon_Black",
        type = "DUNGEON_KILL",
        bossNames = { "Nefarian" },
    },

    -- ------------------------------------------------------------------------
    -- Category 5: Guild Treasury & Economy
    -- ------------------------------------------------------------------------
    {
        id = "ACH_GOLD_1",
        category = "TREASURY",
        title = "Coffers Filling I",
        description = "Accumulate at least 100 Gold in the guild bank.",
        xp = 500,
        icon = "Interface\\Icons\\INV_Misc_Coin_01",
        type = "TREASURY_GOLD",
        targetValue = 100 * 10000, -- in copper
    },
    {
        id = "ACH_GOLD_2",
        category = "TREASURY",
        title = "Coffers Filling II",
        description = "Accumulate at least 500 Gold in the guild bank.",
        xp = 1000,
        icon = "Interface\\Icons\\INV_Misc_Coin_02",
        type = "TREASURY_GOLD",
        targetValue = 500 * 10000,
    },
    {
        id = "ACH_GOLD_3",
        category = "TREASURY",
        title = "Coffers Filling III",
        description = "Accumulate at least 2,000 Gold in the guild bank.",
        xp = 2500,
        icon = "Interface\\Icons\\INV_Misc_Coin_04",
        type = "TREASURY_GOLD",
        targetValue = 2000 * 10000,
    },
    {
        id = "ACH_GOLD_4",
        category = "TREASURY",
        title = "Coffers Filling IV",
        description = "Accumulate at least 10,000 Gold in the guild bank.",
        xp = 5000,
        icon = "Interface\\Icons\\INV_Misc_Coin_06",
        type = "TREASURY_GOLD",
        targetValue = 10000 * 10000,
    },
    {
        id = "ACH_GOLD_5",
        category = "TREASURY",
        title = "Guild Vault of Riches",
        description = "Accumulate at least 50,000 Gold in the guild bank.",
        xp = 10000,
        icon = "Interface\\Icons\\INV_Box_01",
        type = "TREASURY_GOLD",
        targetValue = 50000 * 10000,
    },
    {
        id = "ACH_DEPOSITS_1",
        category = "TREASURY",
        title = "Generous Benefactors",
        description = "Reach 50 individual gold deposits into the guild bank.",
        xp = 1000,
        icon = "Interface\\Icons\\INV_Misc_Bag_10_Green",
        type = "TREASURY_DEPOSITS",
        targetValue = 50,
    },
    {
        id = "ACH_DEPOSITS_2",
        category = "TREASURY",
        title = "Pillars of the Treasury",
        description = "Reach 250 individual gold deposits into the guild bank.",
        xp = 2500,
        icon = "Interface\\Icons\\INV_Misc_Bag_10_Blue",
        type = "TREASURY_DEPOSITS",
        targetValue = 250,
    },

    -- ------------------------------------------------------------------------
    -- Category 6: Professions & Work Orders
    -- ------------------------------------------------------------------------
    {
        id = "ACH_PROF_TEAM",
        category = "PROFESSIONS",
        title = "Working as a Team",
        description = "Have at least one member with 300 Artisan rank in every primary profession.",
        xp = 5000,
        icon = "Interface\\Icons\\INV_Hammer_20",
        type = "PROFESSION_MAX_ALL",
    },
    {
        id = "ACH_PROF_DUAL",
        category = "PROFESSIONS",
        title = "Master Artisans",
        description = "Have at least 10 distinct guild members reach 300 skill in any profession.",
        xp = 2500,
        icon = "Interface\\Icons\\Trade_Engineering",
        type = "PROFESSION_ARTISAN_COUNT",
        targetValue = 10,
    },
    {
        id = "ACH_PROF_ORDERS_1",
        category = "PROFESSIONS",
        title = "Work Order Apprentice",
        description = "Complete 25 guild work orders.",
        xp = 1000,
        icon = "Interface\\Icons\\INV_Scroll_03",
        type = "WORK_ORDERS",
        targetValue = 25,
    },
    {
        id = "ACH_PROF_ORDERS_2",
        category = "PROFESSIONS",
        title = "Industrial Guild",
        description = "Complete 100 guild work orders.",
        xp = 2500,
        icon = "Interface\\Icons\\INV_Scroll_05",
        type = "WORK_ORDERS",
        targetValue = 100,
    },
    {
        id = "ACH_PROF_ORDERS_3",
        category = "PROFESSIONS",
        title = "Grand Manufacturer",
        description = "Complete 500 guild work orders.",
        xp = 5000,
        icon = "Interface\\Icons\\INV_Scroll_08",
        type = "WORK_ORDERS",
        targetValue = 500,
    },

    -- ------------------------------------------------------------------------
    -- Category 7: Roster, Community & Levels
    -- ------------------------------------------------------------------------
    {
        id = "ACH_MEM_25",
        category = "COMMUNITY",
        title = "Gathering the Fellowship",
        description = "Reach 25 total members in the guild roster.",
        xp = 500,
        icon = "Interface\\Icons\\INV_Misc_GroupLooking",
        type = "ROSTER_COUNT",
        targetValue = 25,
    },
    {
        id = "ACH_MEM_50",
        category = "COMMUNITY",
        title = "Growing Legion",
        description = "Reach 50 total members in the guild roster.",
        xp = 1000,
        icon = "Interface\\Icons\\achievement_guildperk_everybodysfriend",
        type = "ROSTER_COUNT",
        targetValue = 50,
    },
    {
        id = "ACH_MEM_100",
        category = "COMMUNITY",
        title = "Army of the Guild",
        description = "Reach 100 total members in the guild roster.",
        xp = 2000,
        icon = "Interface\\Icons\\achievement_guildperk_fasttrack_rank2",
        type = "ROSTER_COUNT",
        targetValue = 100,
    },
    {
        id = "ACH_MEM_250",
        category = "COMMUNITY",
        title = "Grand Battalion",
        description = "Reach 250 total members in the guild roster.",
        xp = 5000,
        icon = "Interface\\Icons\\achievement_guildperk_honorablemention",
        type = "ROSTER_COUNT",
        targetValue = 250,
    },
    {
        id = "ACH_MEM_500",
        category = "COMMUNITY",
        title = "Armored Vanguard",
        description = "Reach 500 total members in the guild roster.",
        xp = 7500,
        icon = "Interface\\Icons\\icon_petfamily_humanoid",
        type = "ROSTER_COUNT",
        targetValue = 500,
    },
    {
        id = "ACH_MEM_750",
        category = "COMMUNITY",
        title = "Thunderous Horde",
        description = "Reach 750 total members in the guild roster.",
        xp = 10000,
        icon = "Interface\\Icons\\inv_11_arenaboss_thunderdrumsalvo",
        type = "ROSTER_COUNT",
        targetValue = 750,
    },
    {
        id = "ACH_MEM_1000",
        category = "COMMUNITY",
        title = "Empire of One Thousand",
        description = "Reach the maximum capacity of 1,000 total members in the guild roster.",
        xp = 15000,
        icon = "Interface\\Icons\\inv_helm_crown_c_01_gold",
        type = "ROSTER_COUNT",
        targetValue = 1000,
    },
    {
        id = "ACH_LV60_5",
        category = "COMMUNITY",
        title = "The Vanguard",
        description = "Have at least 5 guild members reach Level 60.",
        xp = 1500,
        icon = "Interface\\Icons\\Spell_Holy_PrayerOfFortitude",
        type = "ROSTER_LV60",
        targetValue = 5,
    },
    {
        id = "ACH_LV60_20",
        category = "COMMUNITY",
        title = "Army of Veterans",
        description = "Have at least 20 guild members reach Level 60.",
        xp = 3000,
        icon = "Interface\\Icons\\Spell_Holy_GreaterBlessingofKings",
        type = "ROSTER_LV60",
        targetValue = 20,
    },
    {
        id = "ACH_LV60_50",
        category = "COMMUNITY",
        title = "Legion of Champions",
        description = "Have at least 50 guild members reach Level 60.",
        xp = 6000,
        icon = "Interface\\Icons\\Spell_Holy_AuraMastery",
        type = "ROSTER_LV60",
        targetValue = 50,
    },
    {
        id = "ACH_CLASS_DIV",
        category = "COMMUNITY",
        title = "Class Diversity",
        description = "Have at least one Level 60 member representing each faction class.",
        xp = 3500,
        icon = "Interface\\Icons\\INV_Jewelry_Talisman_07",
        type = "CLASS_DIVERSITY",
    },

    -- ------------------------------------------------------------------------
    -- Category 8: PvP & Battlegrounds
    -- ------------------------------------------------------------------------
    {
        id = "ACH_PVP_WSG_1",
        category = "PVP",
        title = "Warsong Outrunners",
        description = "Win 5 Warsong Gulch matches with a guild team.",
        xp = 1000,
        icon = "Interface\\Icons\\inv_archaeology_orcclans_warsongpike",
        type = "PVP_WIN",
        targetValue = 5,
        counterKey = "pvpWins_WSG",
    },
    {
        id = "ACH_PVP_WSG_2",
        category = "PVP",
        title = "Warsong Conquerors",
        description = "Win 25 Warsong Gulch matches with a guild team.",
        xp = 2500,
        icon = "Interface\\Icons\\inv_shield_warsongclan_b_01",
        type = "PVP_WIN",
        targetValue = 25,
        counterKey = "pvpWins_WSG",
    },
    {
        id = "ACH_PVP_AB_1",
        category = "PVP",
        title = "Arathi Basin Defenders",
        description = "Win 5 Arathi Basin matches with a guild team.",
        xp = 1000,
        icon = "Interface\\Icons\\achievement_zone_arathihighlands_01",
        type = "PVP_WIN",
        targetValue = 5,
        counterKey = "pvpWins_AB",
    },
    {
        id = "ACH_PVP_AV_1",
        category = "PVP",
        title = "Stormpike / Frostwolf Clan",
        description = "Win 3 Alterac Valley matches with a guild team.",
        xp = 1500,
        icon = "Interface\\Icons\\Spell_Frost_FrostWard",
        type = "PVP_WIN",
        targetValue = 3,
        counterKey = "pvpWins_AV",
    },
}

-- Lookup index by ID
GLF.Data.AchievementByID = {}
for _, a in ipairs(GLF.Data.Achievements) do
    GLF.Data.AchievementByID[a.id] = a
end

function GLF.Data.GetAchievement(id)
    return GLF.Data.AchievementByID[id]
end
