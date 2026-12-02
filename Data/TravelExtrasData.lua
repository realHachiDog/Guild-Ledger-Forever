-- Guild Ledger: Forever - Data/TravelExtrasData.lua
-- Taxi node elevations (taxiZ), Walk-in Portals, Hearthstone Inns, and Class Teleports
-- Sourced for WoW: Forever (Classic 1-60 + Forever additions)

local _, GLF = ...
GLF.Data = GLF.Data or {}

-- Flight master landing heights (Z) by TaxiNode ID (ensures exact floor in multi-level cities)
GLF.Data.TaxiZ = {
    [2] = 109.6, [4] = 34.1, [5] = 68.7, [6] = 502.2, [7] = 9.1, [8] = 347.3,
    [10] = 131.3, [11] = -43.1, [12] = 41.3, [13] = 58.8, [14] = 26.1, [16] = 22.2,
    [17] = 70.4, [18] = 26.2, [19] = 36.4, [20] = 3.3, [21] = 244.1, [22] = 176.9,
    [23] = 61.2, [25] = 96.1, [26] = 16.3, [27] = 23.3, [28] = 107.2, [29] = 104.3,
    [30] = 90.3, [31] = -39.5, [32] = 10.4, [33] = 232.9, [37] = 193.5, [38] = 4.9,
    [39] = 8.4, [40] = 10.2, [41] = 12.3, [42] = 25.1, [43] = 194.7, [44] = 113.1,
    [45] = 79.1, [48] = 367.4, [49] = 462.3, [52] = 701.5, [53] = 710.7, [55] = 34.6,
    [56] = 21.4, [58] = 5.2, [61] = 104.4, [62] = 489.3, [63] = 489.6, [64] = 100.9,
    [65] = 571.3, [66] = 64.7, [67] = 87.1, [68] = 81.8, [69] = 492.3, [70] = 165.5,
    [71] = 185.5, [72] = 49.8, [73] = 88.9, [74] = 309.3, [75] = 309.6, [76] = 5.4,
    [77] = 95.8, [79] = -187.6, [80] = 11.5,
    [559] = 1658.9, [3203] = 21.6, [3242] = 1108.1, [3276] = 23.2,
}

-- Walk-in portals (one-way a -> b)
GLF.Data.Portals = {
    {
        id = "portal-ruttheran",
        name = "Rut'theran Village",
        a = { "Darnassus", 1, 9947.5, 2630.0, 1457, 1318.7 },
        b = { "Rut'theran Village", 1, 8785.8, 967.0, 1438, 30.2 },
        seconds = 5,
        faction = 3,
    },
    {
        id = "portal-darnassus",
        name = "Darnassus",
        a = { "Rut'theran Village", 1, 8799.4, 969.8, 1438, 30.4 },
        b = { "Darnassus", 1, 9946.3, 2613.0, 1457, 1316.3 },
        seconds = 5,
        faction = 3,
    },
}

-- Class teleports (Mage, Druid, Shaman Astral Recall)
GLF.Data.Teleports = {
    { spell = 556,   name = "Astral Recall",        cast = 10, bind = true },
    { spell = 3561,  name = "Teleport: Stormwind",  cast = 10, reagent = 17031, faction = 1, to = { "Stormwind",     0, -9003.5, 870.0 } },
    { spell = 3562,  name = "Teleport: Ironforge",  cast = 10, reagent = 17031, faction = 1, to = { "Ironforge",     0, -4613.6, -915.4 } },
    { spell = 3565,  name = "Teleport: Darnassus",  cast = 10, reagent = 17031, faction = 1, to = { "Darnassus",     1,  9664.1, 2526.4 } },
    { spell = 3567,  name = "Teleport: Orgrimmar",  cast = 10, reagent = 17031, faction = 2, to = { "Orgrimmar",     1,  1469.9, -4221.5 } },
    { spell = 3563,  name = "Teleport: Undercity",  cast = 10, reagent = 17031, faction = 2, to = { "Undercity",     0,  1773.5, 61.1 } },
    { spell = 3566,  name = "Teleport: Thunder Bluff", cast = 10, reagent = 17031, faction = 2, to = { "Thunder Bluff", 1, -965.0, 283.4 } },
    { spell = 18960, name = "Teleport: Moonglade",  cast = 10, faction = 3,     to = { "Moonglade",     1,  7991.9, -2679.8 } },
}

-- Hearthstone bind locations (matching GetBindLocation() text -> continent, wx, wy)
GLF.Data.Inns = {
    { names = { "Aerie Peak", "Wildhammer Keep" },       c = 0, wx = 399.7,    wy = -2119.8 },
    { names = { "Astranaar" },                           c = 1, wx = 2781.0,   wy = -433.1 },
    { names = { "Auberdine" },                           c = 1, wx = 6406.3,   wy = 515.5 },
    { names = { "Bloodhoof Village" },                   c = 1, wx = -2365.2,  wy = -347.4 },
    { names = { "Booty Bay" },                           c = 0, wx = -14457.6, wy = 495.3 },
    { names = { "Camp Mojache" },                        c = 1, wx = -4460.0,  wy = 243.1 },
    { names = { "Camp Taurajo" },                        c = 1, wx = -2376.4,  wy = -1995.9 },
    { names = { "Cenarion Hold" },                       c = 1, wx = -6868.0,  wy = 730.0 },
    { names = { "Craftsmen's Terrace", "Darnassus" },    c = 1, wx = 10127.9,  wy = 2224.8 },
    { names = { "Darkshire" },                           c = 0, wx = -10516.0, wy = -1161.2 },
    { names = { "Deepwater Tavern", "Menethil Harbor" }, c = 0, wx = -3827.9,  wy = -832.1 },
    { names = { "Dolanaar" },                            c = 1, wx = 9802.1,   wy = 982.6 },
    { names = { "Everlook" },                            c = 1, wx = 6695.4,   wy = -4673.2 },
    { names = { "Farholde Keep" },                       c = 0, wx = -9186.9,  wy = -5023.8 },
    { names = { "Feathermoon Stronghold" },              c = 1, wx = -4381.7,  wy = 3289.3 },
    { names = { "Freewind Post" },                       c = 1, wx = -5477.9,  wy = -2460.4 },
    { names = { "Gadgetzan" },                           c = 1, wx = -7158.9,  wy = -3841.9 },
    { names = { "Gallows' End Tavern", "Brill" },        c = 0, wx = 2269.5,   wy = 244.4 },
    { names = { "Goldshire" },                           c = 0, wx = -9462.6,  wy = 16.2 },
    { names = { "Grom'gol Base Camp" },                  c = 0, wx = -12434.4, wy = 211.4 },
    { names = { "Hammerfall" },                          c = 0, wx = -912.4,   wy = -3524.9 },
    { names = { "Ironforge" },                           c = 0, wx = -4840.7,  wy = -857.1 },
    { names = { "Kargath" },                             c = 0, wx = -6650.1,  wy = -2149.3 },
    { names = { "Lakeshire" },                           c = 0, wx = -9224.0,  wy = -2157.1 },
    { names = { "Light's Hope Chapel" },                 c = 0, wx = 2300.8,   wy = -5345.1 },
    { names = { "Nijel's Point" },                       c = 1, wx = 255.7,    wy = 1253.9 },
    { names = { "Orgrimmar" },                           c = 1, wx = 1634.0,   wy = -4439.4 },
    { names = { "Powderfuse Port" },                     c = 0, wx = -8212.0,  wy = -5712.0 },
    { names = { "Ratchet" },                             c = 1, wx = -1050.1,  wy = -3664.8 },
    { names = { "Razor Hill" },                          c = 1, wx = 340.5,    wy = -4686.1 },
    { names = { "Revantusk Village" },                   c = 0, wx = -622.1,   wy = -4583.4 },
    { names = { "Rog'mar" },                             c = 0, wx = -7925.5,  wy = -4705.2 },
    { names = { "Sentinel Hill" },                       c = 0, wx = -10653.2, wy = 1166.6 },
    { names = { "Shadowprey Village" },                  c = 1, wx = -1592.8,  wy = 3150.3 },
    { names = { "Southshore" },                          c = 0, wx = -857.2,   wy = -570.8 },
    { names = { "Splintertree Post" },                   c = 1, wx = 2341.7,   wy = -2566.8 },
    { names = { "Stonard" },                             c = 0, wx = -10487.3, wy = -3258.8 },
    { names = { "Stonetalon Peak" },                     c = 1, wx = 2729.8,   wy = 1498.1 },
    { names = { "Stormwind City", "Stormwind" },         c = 0, wx = -8867.7,  wy = 673.6 },
    { names = { "Stoutlager Inn", "Thelsamar" },         c = 0, wx = -5377.9,  wy = -2973.8 },
    { names = { "Summit of Eternity" },                  c = 1, wx = 5111.0,   wy = -3384.2 },
    { names = { "Sun Rock Retreat" },                    c = 1, wx = 893.6,    wy = 927.7 },
    { names = { "Tarren Mill" },                         c = 0, wx = -6.0,     wy = -942.3 },
    { names = { "The Crossroads", "Crossroads" },        c = 1, wx = -406.9,   wy = -2645.4 },
    { names = { "The Sepulcher" },                       c = 0, wx = 510.8,    wy = 1636.4 },
    { names = { "Theramore Isle", "Theramore" },         c = 1, wx = -3616.0,  wy = -4471.0 },
    { names = { "Thunder Bluff" },                       c = 1, wx = -1300.3,  wy = 38.5 },
    { names = { "Thunderbrew Distillery", "Kharanos" },  c = 0, wx = -5601.5,  wy = -531.4 },
    { names = { "Undercity" },                           c = 0, wx = 1635.4,   wy = 223.3 },
}
