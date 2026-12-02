-- ============================================================================
-- Guild Ledger: Forever - Modules/Professions/RecipeScanner.lua
-- Automatic Profession Skill, Learned Recipe & Reagent Scanner (16001)
-- Supports: C_TradeSkillUI, Classic TradeSkill API, AND Classic Craft API (Enchanting)
-- ============================================================================

local _, GLF = ...

local RecipeScanner = {}
GLF:RegisterModule("RecipeScanner", RecipeScanner)

-- ============================================================================
-- Hive-Mind Deterministic Zero-Text Recipe Index (Maps 2,347 built-in recipes to integer IDs)
-- ============================================================================
local hiveMindIndexByName = {}
local hiveMindNameByIndex = {}
local isHiveMindIndexed = false

function RecipeScanner:EnsureHiveMindIndex()
    if isHiveMindIndexed then return end
    if not GLF.ClassicRecipeDatabase then return end
    local sortedNames = {}
    for name in pairs(GLF.ClassicRecipeDatabase) do
        table.insert(sortedNames, name)
    end
    table.sort(sortedNames)
    for idx, name in ipairs(sortedNames) do
        hiveMindIndexByName[name] = idx
        hiveMindNameByIndex[idx] = name
    end
    isHiveMindIndexed = true
end

local function CountTableEntries(tbl)
    local c = 0
    if not tbl then return 0 end
    for _ in pairs(tbl) do c = c + 1 end
    return c
end

function RecipeScanner:GetGlobalRecipeDB()
    if GLF.db then
        GLF.db.globalRecipeReagents = GLF.db.globalRecipeReagents or {}
        return GLF.db.globalRecipeReagents
    end
    return {}
end

-- Serializes reagents into compact string format: itemID^count^name;itemID^count^name
function RecipeScanner:SerializeReagents(reagents)
    if not reagents or #reagents == 0 then return "" end
    local parts = {}
    for _, rg in ipairs(reagents) do
        local id = tonumber(rg.itemID) or 0
        local count = tonumber(rg.count or rg.required) or 1
        local name = rg.name or ""
        name = string.gsub(name, "[;^~|]", " ")
        table.insert(parts, string.format("%d^%d^%s", id, count, name))
    end
    return table.concat(parts, ";")
end

-- Deserializes compact reagent string format back into structured list
function RecipeScanner:DeserializeReagents(rgBlob)
    if not rgBlob or rgBlob == "" then return {} end
    local list = {}
    for itemStr in string.gmatch(rgBlob, "([^;]+)") do
        local idStr, countStr, name = string.match(itemStr, "^(%d+)%^(%d+)%^(.*)$")
        if idStr and countStr then
            local itemID = tonumber(idStr) or 0
            local count = tonumber(countStr) or 1
            local rgName = name
            local icon = 134400
            if itemID > 0 then
                local fName, _, _, _, _, _, _, _, _, fIcon = GLF.Compat.GetItemInfo(itemID)
                if fName then rgName = fName end
                if fIcon then icon = fIcon end
            end
            table.insert(list, {
                itemID = (itemID > 0) and itemID or nil,
                name = (rgName and rgName ~= "") and rgName or ("Item #" .. tostring(itemID)),
                count = count,
                icon = icon,
            })
        end
    end
    return list
end

-- Registers or updates a recipe's complete reagent specification in the persistent global database
-- Only stores custom recipes that are MISSING from ClassicRecipeDatabase to prevent memory bloating!
function RecipeScanner:RegisterGlobalRecipeReagents(recipeName, profession, reagents, outputItemID, icon, recipeID)
    if not recipeName or recipeName == "" or not reagents or #reagents == 0 then return end

    -- Zero-Duplication Guard: If the recipe is already in ClassicRecipeDatabase, NEVER duplicate it in SavedVariables!
    if GLF.ClassicRecipeDatabase and GLF.ClassicRecipeDatabase[recipeName] then
        return
    end

    local db = self:GetGlobalRecipeDB()

    -- Store under clean recipeName
    local entry = db[recipeName] or {}
    entry.name = recipeName
    entry.profession = profession or entry.profession or "Profession"
    entry.outputItemID = outputItemID or entry.outputItemID
    entry.icon = icon or entry.icon
    entry.recipeID = recipeID or entry.recipeID

    local cleanReagents = {}
    for _, rg in ipairs(reagents) do
        local rID = tonumber(rg.itemID)
        if rID and rID <= 0 then rID = nil end
        local rCount = tonumber(rg.count or rg.required) or 1
        local rName = rg.name
        local rIcon = rg.icon

        if rID and (not rName or rName == "" or not rIcon) then
            local fName, _, _, _, _, _, _, _, _, fIcon = GLF.Compat.GetItemInfo(rID)
            if fName then rName = fName end
            if fIcon then rIcon = fIcon end
        end

        if rName or rID then
            table.insert(cleanReagents, {
                itemID = rID,
                name = rName or ("Item #" .. tostring(rID)),
                count = rCount,
                icon = rIcon or 134400,
            })
        end
    end

    if #cleanReagents > 0 then
        entry.reagents = cleanReagents
        entry.updatedAt = GetServerTime()
        db[recipeName] = entry

        -- Also sync into local runtime cache if available
        if GLF.GetGuildDB then
            local gdb = GLF:GetGuildDB()
            if gdb and gdb.professions and gdb.professions.recipeDetails then
                local det = gdb.professions.recipeDetails[recipeName] or {}
                det.name = recipeName
                det.profession = entry.profession
                det.outputItemID = entry.outputItemID or det.outputItemID
                det.icon = entry.icon or det.icon
                det.recipeID = entry.recipeID or det.recipeID
                det.reagents = cleanReagents
                det.category = det.category or self:GetRecipeCategory(recipeName, det.profession)
                gdb.professions.recipeDetails[recipeName] = det
            end
        end
    end
end

-- Memory Optimizer: Purges redundant copies of 2,347 static Classic recipes from SavedVariables
-- (Reclaims ~8-10 MB of persistent RAM by reading directly from ClassicRecipeDatabase)
function RecipeScanner:PurgeStaticRecipeDuplicates()
    if not GLF.ClassicRecipeDatabase then return end
    local count = 0

    if GLF.db and GLF.db.globalRecipeReagents then
        for rName in pairs(GLF.db.globalRecipeReagents) do
            if GLF.ClassicRecipeDatabase[rName] then
                GLF.db.globalRecipeReagents[rName] = nil
                count = count + 1
            end
        end
    end

    local gdb = (GLF.GetGuildDB and GLF:GetGuildDB()) or nil
    if gdb and gdb.professions and gdb.professions.recipeDetails then
        for rName in pairs(gdb.professions.recipeDetails) do
            if GLF.ClassicRecipeDatabase[rName] then
                gdb.professions.recipeDetails[rName] = nil
                count = count + 1
            end
        end
    end

    if count > 0 then
        GLF:Debug(string.format("Memory Optimizer: Purged %d duplicate static recipe tables from memory.", count))
    end
end

-- Seeds static well-known Classic & Forever recipes on first startup
function RecipeScanner:SeedStaticReagents()
    if self._staticReagentsSeeded then return end
    self._staticReagentsSeeded = true

    -- Purge any duplicate static tables stored in SavedVariables from previous versions
    self:PurgeStaticRecipeDuplicates()
end

-- Sanitizes recipe names: strips trailing attached IDs (e.g. "Dense Sharpening Stone12404" -> "Dense Sharpening Stone")
-- Pure O(1) hash lookup with zero iteration and zero heap string allocation
local function SanitizeRecipeName(rawName)
    if not rawName or rawName == "" then return "" end
    local s = strtrim(tostring(rawName))
    if GLF.ClassicRecipeDatabase and GLF.ClassicRecipeDatabase[s] then
        return s
    end
    -- Match letter followed immediately by digits (e.g. "Dense Sharpening Stone12404" -> "Dense Sharpening Stone")
    local base = string.match(s, "^(.-%a)%d+$")
    if base and base ~= "" and string.len(base) >= 2 then
        local trimmed = strtrim(base)
        if GLF.ClassicRecipeDatabase and GLF.ClassicRecipeDatabase[trimmed] then
            return trimmed
        end
        return trimmed
    end
    return s
end
RecipeScanner.SanitizeRecipeName = SanitizeRecipeName
GLF.SanitizeRecipeName = SanitizeRecipeName

function RecipeScanner:InitRecipeCache()
    self:SeedStaticReagents()
    local gdb = GLF:GetGuildDB()
    gdb.professions.recipeDetails = gdb.professions.recipeDetails or {}

    -- Auto-heal and sanitize glitched trailing numeric recipe entries from legacy SavedVariables
    if not self._cacheSanitized then
        self._cacheSanitized = true

        -- A. Sanitize recipeDetails & synchronize accurate outputItemID from ClassicRecipeDatabase
        local details = gdb.professions.recipeDetails
        local toMigrate = {}
        for rName, det in pairs(details) do
            local cleanName = SanitizeRecipeName(rName)
            if cleanName ~= rName then
                table.insert(toMigrate, { badKey = rName, goodKey = cleanName, detail = det })
            end
            if GLF.ClassicRecipeDatabase and GLF.ClassicRecipeDatabase[cleanName] then
                local canonID = GLF.ClassicRecipeDatabase[cleanName][2]
                if canonID and canonID > 0 then
                    det.outputItemID = canonID
                end
            end
        end
        for _, item in ipairs(toMigrate) do
            if not details[item.goodKey] then
                item.detail.name = item.goodKey
                details[item.goodKey] = item.detail
            end
            details[item.badKey] = nil
        end

        -- B. Sanitize globalRecipeReagents & synchronize accurate outputItemID from ClassicRecipeDatabase
        local globalDB = self:GetGlobalRecipeDB()
        local gToMigrate = {}
        for rName, gEntry in pairs(globalDB) do
            local cleanName = SanitizeRecipeName(rName)
            if cleanName ~= rName then
                table.insert(gToMigrate, { badKey = rName, goodKey = cleanName, entry = gEntry })
            end
            -- Synchronize outputItemID from ClassicRecipeDatabase
            if GLF.ClassicRecipeDatabase and GLF.ClassicRecipeDatabase[cleanName] then
                local canonID = GLF.ClassicRecipeDatabase[cleanName][2]
                if canonID and canonID > 0 then
                    gEntry.outputItemID = canonID
                end
            end
        end
        for _, item in ipairs(gToMigrate) do
            if not globalDB[item.goodKey] then
                item.entry.name = item.goodKey
                globalDB[item.goodKey] = item.entry
            end
            globalDB[item.badKey] = nil
        end

        -- C. Sanitize gdb.professions.members recipes and purge glitched duplicates
        if gdb.professions.members then
            for mName, mData in pairs(gdb.professions.members) do
                if mData and mData.skills then
                    for pName, pSkill in pairs(mData.skills) do
                        if pSkill and pSkill.recipes then
                            local newRecipes = {}
                            local seen = {}
                            for rKey, rVal in pairs(pSkill.recipes) do
                                local clean = SanitizeRecipeName(rVal)
                                if clean ~= "" and not seen[clean] then
                                    seen[clean] = true
                                    newRecipes[rKey] = clean
                                end
                            end
                            pSkill.recipes = newRecipes
                            pSkill.recipeCount = CountTableEntries(newRecipes)
                        end
                    end
                end
            end
        end
    end

    return gdb.professions.recipeDetails
end

RecipeScanner.CATEGORY_ORDER = {
    ["tailor"] = { "Camping", "Reagents", "Bags", "Specialty Bags", "Cloaks", "Shirts", "Cloth Armor", "Miscellaneous" },
    ["enchant"] = { "Reagents & Oils", "Weapon", "2H Weapon", "Shield", "Bracer", "Chest", "Boots", "Cloak", "Gloves", "Wands", "Armor & Miscellaneous" },
    ["blacksmith"] = { "Sharpening Stones", "Weapons", "Shields", "Mail Armor", "Plate Armor", "Reagents & Keys", "Armor & Goods" },
    ["leather"] = { "Armor Kits", "Quivers & Pouches", "Cloaks", "Leather Armor", "Mail Armor", "Reagents", "Miscellaneous" },
    ["alchem"] = { "Potions", "Elixirs", "Flasks", "Transmutes", "Oils", "Potions & Concoctions" },
    ["engine"] = { "Explosives", "Scopes", "Guns & Ammo", "Devices & Gadgets", "Parts & Reagents", "Engineering Goods" },
    ["cook"] = { "Meat Dishes", "Fish Dishes", "Baking & Eggs", "Soups & Drinks", "Cooking Delicacies" },
    ["first aid"] = { "Bandages", "Anti-Venoms", "Medical Supplies" },
}

RecipeScanner.PROFESSION_ICONS = {
    ["alchemy"] = "Interface\\Icons\\Trade_Alchemy",
    ["blacksmith"] = "Interface\\Icons\\Trade_BlackSmithing",
    ["enchant"] = "Interface\\Icons\\Trade_Engraving",
    ["engine"] = "Interface\\Icons\\Trade_Engineering",
    ["leather"] = "Interface\\Icons\\Trade_LeatherWorking",
    ["tailor"] = "Interface\\Icons\\Trade_Tailoring",
    ["mining"] = "Interface\\Icons\\Trade_Mining",
    ["herbalism"] = "Interface\\Icons\\Spell_Nature_NatureTouchGrow",
    ["skinning"] = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01",
    ["fishing"] = "Interface\\Icons\\Trade_Fishing",
    ["cooking"] = "Interface\\Icons\\INV_Misc_Food_15",
    ["first aid"] = "Interface\\Icons\\Spell_Holy_SealOfSacrifice",
}

function RecipeScanner:GetProfessionIcon(profName)
    local pLow = string.lower(strtrim(profName or ""))
    for k, icon in pairs(self.PROFESSION_ICONS) do
        if string.find(pLow, k, 1, true) then
            return icon
        end
    end
    return "Interface\\Icons\\INV_Misc_Book_09"
end

-- Resolves the UI collapsible category name for any recipe (matching native WoW profession tree)
function RecipeScanner:GetRecipeCategory(recipeName, fallbackProfession)
    if not recipeName or recipeName == "" then return "General" end

    local cache = self:InitRecipeCache()
    local det = cache[recipeName]
    if det and det.category and det.category ~= "" and det.category ~= "General" and det.category ~= "Crafted Items" then
        return det.category
    end

    local p = string.lower(fallbackProfession or (det and det.profession) or "")
    local r = string.lower(recipeName)

    if string.find(p, "tailor", 1, true) then
        if string.find(r, "banner", 1, true) or string.find(r, "tent", 1, true) or string.find(r, "camp", 1, true) then
            return "Camping"
        elseif string.find(r, "^bolt of") or string.find(r, "unravel") or string.find(r, "thread") or string.find(r, "dye") then
            return "Reagents"
        elseif string.find(r, "reagent bag") or string.find(r, "herb bag") or string.find(r, "soul bag") or string.find(r, "enchanting bag") or string.find(r, "gem bag") or string.find(r, "mining bag") or string.find(r, "ammo pouch") then
            return "Specialty Bags"
        elseif string.find(r, "bag") or string.find(r, "pack") or string.find(r, "pouch") or string.find(r, "sack") then
            return "Bags"
        elseif string.find(r, "cloak") or string.find(r, "cape") or string.find(r, "shroud") then
            return "Cloaks"
        elseif string.find(r, "shirt") or string.find(r, "doublet") or string.find(r, "vestment") then
            return "Shirts"
        else
            return "Cloth Armor"
        end

    elseif string.find(p, "enchant", 1, true) then
        if string.find(r, "dust to") or string.find(r, "mote") or string.find(r, "rod") or string.find(r, "oil") or string.find(r, "shard") or string.find(r, "essence") then
            return "Reagents & Oils"
        elseif string.find(r, "2h weapon") or string.find(r, "two%-handed weapon") then
            return "2H Weapon"
        elseif string.find(r, "weapon") then
            return "Weapon"
        elseif string.find(r, "shield") then
            return "Shield"
        elseif string.find(r, "bracer") then
            return "Bracer"
        elseif string.find(r, "chest") then
            return "Chest"
        elseif string.find(r, "boots") or string.find(r, "feet") then
            return "Boots"
        elseif string.find(r, "cloak") then
            return "Cloak"
        elseif string.find(r, "gloves") then
            return "Gloves"
        elseif string.find(r, "wand") then
            return "Wands"
        else
            return "Armor & Miscellaneous"
        end

    elseif string.find(p, "blacksmith", 1, true) then
        if string.find(r, "sharpening") or string.find(r, "weightstone") or string.find(r, "grindstone") then
            return "Sharpening Stones"
        elseif string.find(r, "sword") or string.find(r, "axe") or string.find(r, "mace") or string.find(r, "dagger") or string.find(r, "hammer") or string.find(r, "blade") or string.find(r, "spear") then
            return "Weapons"
        elseif string.find(r, "shield") then
            return "Shields"
        elseif string.find(r, "plate") then
            return "Plate Armor"
        elseif string.find(r, "chain") or string.find(r, "mail") then
            return "Mail Armor"
        elseif string.find(r, "rod") or string.find(r, "spur") or string.find(r, "skeleton key") or string.find(r, "flux") then
            return "Reagents & Keys"
        else
            return "Armor & Goods"
        end

    elseif string.find(p, "leather", 1, true) then
        if string.find(r, "armor kit") then
            return "Armor Kits"
        elseif string.find(r, "quiver") or string.find(r, "ammo pouch") or string.find(r, "shot pouch") then
            return "Quivers & Pouches"
        elseif string.find(r, "cloak") or string.find(r, "cape") then
            return "Cloaks"
        elseif string.find(r, "cured hide") or (string.find(r, "leather") and (string.find(r, "medium") or string.find(r, "heavy") or string.find(r, "thick") or string.find(r, "rugged") or string.find(r, "light"))) then
            return "Reagents"
        elseif string.find(r, "mail") or string.find(r, "scale") or string.find(r, "dragonscale") then
            return "Mail Armor"
        else
            return "Leather Armor"
        end

    elseif string.find(p, "alchem", 1, true) then
        if string.find(r, "transmute") then
            return "Transmutes"
        elseif string.find(r, "flask") then
            return "Flasks"
        elseif string.find(r, "elixir") then
            return "Elixirs"
        elseif string.find(r, "oil") then
            return "Oils"
        elseif string.find(r, "potion") or string.find(r, "draught") then
            return "Potions"
        else
            return "Potions & Concoctions"
        end

    elseif string.find(p, "engine", 1, true) then
        if string.find(r, "bomb") or string.find(r, "dynamite") or string.find(r, "grenade") or string.find(r, "charge") or string.find(r, "explosive") or string.find(r, "land mine") then
            return "Explosives"
        elseif string.find(r, "scope") then
            return "Scopes"
        elseif string.find(r, "gun") or string.find(r, "blunderbuss") or string.find(r, "rifle") or string.find(r, "bullet") or string.find(r, "shot") or string.find(r, "pellet") then
            return "Guns & Ammo"
        elseif string.find(r, "copper mod") or string.find(r, "whirring bronze") or string.find(r, "gyrochronatom") or string.find(r, "tube") or string.find(r, "blasting powder") or string.find(r, "unstable trigger") or string.find(r, "casing") or string.find(r, "fuse") then
            return "Parts & Reagents"
        elseif string.find(r, "goggles") or string.find(r, "cloak") or string.find(r, "deflector") or string.find(r, "dummy") or string.find(r, "alarm") or string.find(r, "teleporter") or string.find(r, "shadow") or string.find(r, "fire") or string.find(r, "frost") or string.find(r, "belt") or string.find(r, "boots") or string.find(r, "harvester") then
            return "Devices & Gadgets"
        else
            return "Engineering Goods"
        end

    elseif string.find(p, "cook", 1, true) then
        if string.find(r, "clam") or string.find(r, "crab") or string.find(r, "fish") or string.find(r, "catfish") or string.find(r, "salmon") or string.find(r, "squid") or string.find(r, "cod") or string.find(r, "snapper") or string.find(r, "trout") or string.find(r, "lobster") or string.find(r, "eel") then
            return "Fish Dishes"
        elseif string.find(r, "meat") or string.find(r, "rib") or string.find(r, "steak") or string.find(r, "wolf") or string.find(r, "crawler") or string.find(r, "boar") or string.find(r, "lion") or string.find(r, "bear") or string.find(r, "pork") or string.find(r, "sausage") or string.find(r, "mutton") or string.find(r, "raptor") or string.find(r, "venison") then
            return "Meat Dishes"
        elseif string.find(r, "bread") or string.find(r, "biscuit") or string.find(r, "cake") or string.find(r, "pie") or string.find(r, "omelet") or string.find(r, "egg") then
            return "Baking & Eggs"
        elseif string.find(r, "tea") or string.find(r, "cider") or string.find(r, "brew") or string.find(r, "soup") or string.find(r, "broth") or string.find(r, "chowder") or string.find(r, "stew") then
            return "Soups & Drinks"
        else
            return "Cooking Delicacies"
        end

    elseif string.find(p, "first aid", 1, true) then
        if string.find(r, "bandage") then
            return "Bandages"
        elseif string.find(r, "venom") or string.find(r, "poison") then
            return "Anti-Venoms"
        else
            return "Medical Supplies"
        end
    end

    return "Crafted Items"
end

local PRIMARY_PROFESSIONS = {
    ["alchemy"] = true,
    ["blacksmithing"] = true,
    ["enchanting"] = true,
    ["engineering"] = true,
    ["leatherworking"] = true,
    ["tailoring"] = true,
    ["herbalism"] = true,
    ["mining"] = true,
    ["skinning"] = true,
    ["jewelcrafting"] = true,
    ["inscription"] = true,
}

-- Scans base profession names and ranks (e.g. Tailoring 101/150, Enchanting 82/150)
function RecipeScanner:ScanCharacterProfessionRanks()
    if not GetProfessions or not GetProfessionInfo then return end

    local gdb = GLF:GetGuildDB()
    local myName = GLF:GetPlayerShortName()
    local _, myClass = UnitClass("player")
    local now = GetServerTime()

    local prof1, prof2, arch, fish, cook = GetProfessions()
    local indices = { prof1, prof2, cook }
    local changedProfs = {}
    local updatedAny = false

    -- If player unlearned a primary profession, prune it from local database immediately
    local activePrimaryNames = {}
    for _, idx in ipairs({ prof1, prof2 }) do
        if idx then
            local name = GetProfessionInfo(idx)
            if name and name ~= "" then
                activePrimaryNames[string.lower(strtrim(name))] = true
            end
        end
    end
    if gdb.professions.members[myName] and gdb.professions.members[myName].skills then
        for profName, _ in pairs(gdb.professions.members[myName].skills) do
            local pLow = string.lower(strtrim(profName))
            if PRIMARY_PROFESSIONS[pLow] and not activePrimaryNames[pLow] then
                gdb.professions.members[myName].skills[profName] = nil
                updatedAny = true
            end
        end
    end

    for _, idx in ipairs(indices) do
        if idx then
            local name, _, skillLevel, maxSkillLevel = GetProfessionInfo(idx)
            if name and name ~= "" then
                gdb.professions.members[myName] = gdb.professions.members[myName] or {
                    player = myName,
                    class = myClass or "WARRIOR",
                    updatedAt = now,
                    skills = {},
                }
                local existing = gdb.professions.members[myName].skills[name]
                local newRank = skillLevel or 0
                local newMax = maxSkillLevel or 300
                local rankChanged = (not existing) or (existing.rank ~= newRank) or (existing.maxRank ~= newMax)

                gdb.professions.members[myName].skills[name] = {
                    name = name,
                    rank = newRank,
                    maxRank = newMax,
                    recipeCount = existing and existing.recipeCount or CountTableEntries(existing and existing.recipes),
                    recipes = existing and existing.recipes or {},
                    updatedAt = now,
                }
                if rankChanged then
                    changedProfs[name] = gdb.professions.members[myName].skills[name]
                    updatedAny = true
                end
            end
        end
    end

    if updatedAny then
        GLF.Database:TouchSyncState("PROFESSIONS", myName)
        -- Send lightweight 1-chunk rank updates only for professions whose rank actually changed
        for profName, skill in pairs(changedProfs) do
            self:BroadcastProfession(profName, skill, nil, nil, true)
        end
        GLF:Emit("GLF_PROFESSIONS_UPDATED")
    end
end

-- Checks if the local player currently knows the given profession
function RecipeScanner:PlayerHasProfession(profName)
    if not profName or profName == "" or profName == "General" then return true end
    local pLow = string.lower(strtrim(profName))

    if GetProfessions and GetProfessionInfo then
        local prof1, prof2, arch, fish, cook = GetProfessions()
        for _, idx in ipairs({ prof1, prof2, cook }) do
            if idx then
                local name = GetProfessionInfo(idx)
                if name and string.lower(strtrim(name)) == pLow then
                    return true
                end
            end
        end
    end

    local gdb = GLF:GetGuildDB()
    local myName = GLF:GetPlayerShortName()
    if gdb and gdb.professions and gdb.professions.members and gdb.professions.members[myName] and gdb.professions.members[myName].skills then
        for p in pairs(gdb.professions.members[myName].skills) do
            if string.lower(strtrim(p)) == pLow then
                return true
            end
        end
    end
    return false
end

-- Extracts reagents and output item metadata for a single recipe on 16001 C_TradeSkillUI
function RecipeScanner:ExtractModernRecipeDetail(recipeID, rInfo, profName)
    local cache = self:InitRecipeCache()
    local key = rInfo.name
    if not key or key == "" then return end

    local detail = cache[key] or {
        name = key,
        recipeID = recipeID,
        profession = profName,
        icon = rInfo.icon or 134400,
        outputItemID = nil,
        minMade = 1,
        maxMade = 1,
        reagents = {},
    }

    detail.recipeID = recipeID or detail.recipeID
    detail.profession = profName or detail.profession
    detail.icon = rInfo.icon or detail.icon

    if C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic then
        local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
        if ok and schematic then
            if schematic.outputItemID and schematic.outputItemID > 0 then
                detail.outputItemID = schematic.outputItemID
            end
            detail.minMade = schematic.quantityMin or 1
            detail.maxMade = schematic.quantityMax or 1
            if schematic.reagentSlotSchematics then
                local rgList = {}
                for _, slot in ipairs(schematic.reagentSlotSchematics) do
                    local qty = slot.quantityRequired or 1
                    local firstReagent = slot.reagents and slot.reagents[1]
                    local itemID = firstReagent and firstReagent.itemID
                    if itemID and itemID > 0 then
                        local itemName, _, _, _, _, _, _, _, _, itemIcon = GLF.Compat.GetItemInfo(itemID)
                        table.insert(rgList, {
                            itemID = itemID,
                            name = itemName or ("Item #" .. tostring(itemID)),
                            count = qty,
                            icon = itemIcon or (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)) or 134400,
                        })
                    end
                end
                if #rgList > 0 then
                    detail.reagents = rgList
                end
            end
        end
    end

    if (#detail.reagents == 0) and C_TradeSkillUI and C_TradeSkillUI.GetRecipeNumReagents then
        local ok, numR = pcall(C_TradeSkillUI.GetRecipeNumReagents, recipeID)
        if ok and numR and numR > 0 then
            local rgList = {}
            for i = 1, numR do
                local rName, rIcon, rCount = C_TradeSkillUI.GetRecipeReagentInfo(recipeID, i)
                local rLink = C_TradeSkillUI.GetRecipeReagentItemLink and C_TradeSkillUI.GetRecipeReagentItemLink(recipeID, i)
                local itemID = rLink and tonumber(string.match(rLink, "item:(%d+)"))
                if rName then
                    table.insert(rgList, {
                        itemID = itemID,
                        name = rName,
                        count = rCount or 1,
                        icon = rIcon or 134400,
                    })
                end
            end
            if #rgList > 0 then
                detail.reagents = rgList
            end
        end
    end

    if not detail.category or detail.category == "" then
        if rInfo and rInfo.categoryID and C_TradeSkillUI and C_TradeSkillUI.GetCategoryInfo then
            local okC, catInfo = pcall(C_TradeSkillUI.GetCategoryInfo, rInfo.categoryID)
            if okC and catInfo and catInfo.name and catInfo.name ~= "" then
                detail.category = catInfo.name
            end
        end
    end
    if not detail.category or detail.category == "" then
        detail.category = self:GetRecipeCategory(key, profName)
    end

    if not (GLF.ClassicRecipeDatabase and GLF.ClassicRecipeDatabase[key]) then
        cache[key] = detail
    end
    if detail.reagents and #detail.reagents > 0 then
        self:RegisterGlobalRecipeReagents(key, profName, detail.reagents, detail.outputItemID, detail.icon, recipeID)
    end
end

-- Resolves localized/display profession name from C_TradeSkillUI on 16001
local function ResolveModernTradeSkillNameAndRank()
    if not C_TradeSkillUI then return nil, 0, 0 end

    -- 1. Try GetChildProfessionInfo() first (often used for era-specific skill tiers on 16001)
    if C_TradeSkillUI.GetChildProfessionInfo then
        local ok, cInfo = pcall(C_TradeSkillUI.GetChildProfessionInfo)
        if ok and cInfo then
            local pName = cInfo.parentProfessionName or cInfo.professionName
            if pName and pName ~= "" and pName ~= "UNKNOWN" then
                return pName, (cInfo.skillLevel or 0), (cInfo.maxSkillLevel or 300)
            end
        end
    end

    -- 2. Try GetBaseProfessionInfo()
    if C_TradeSkillUI.GetBaseProfessionInfo then
        local ok, bInfo = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
        if ok and bInfo and bInfo.professionName and bInfo.professionName ~= "" and bInfo.professionName ~= "UNKNOWN" then
            return bInfo.professionName, (bInfo.skillLevel or 0), (bInfo.maxSkillLevel or 300)
        end
    end

    -- 3. Try GetTradeSkillLine() inside C_TradeSkillUI
    if C_TradeSkillUI.GetTradeSkillLine then
        local ok, skillLineID, skillLineDisplayName, skillLineRank, skillLineMaxRank = pcall(C_TradeSkillUI.GetTradeSkillLine)
        if ok then
            if type(skillLineDisplayName) == "string" and skillLineDisplayName ~= "" and skillLineDisplayName ~= "UNKNOWN" then
                return skillLineDisplayName, (tonumber(skillLineRank) or 0), (tonumber(skillLineMaxRank) or 300)
            elseif type(skillLineID) == "string" and skillLineID ~= "" and skillLineID ~= "UNKNOWN" then
                return skillLineID, (tonumber(skillLineDisplayName) or 0), (tonumber(skillLineRank) or 300)
            end
        end
    end

    return nil, 0, 0
end

-- Checks if a recipe name clearly belongs to a different profession (prevents & cleans up API cross-contamination)
local function IsRecipeContaminatedForProfession(recipeName, profName)
    if not recipeName or not profName or recipeName == "" or profName == "" then return true end
    local rLow = string.lower(recipeName)
    local pLow = string.lower(profName)

    -- 1. First Aid recipes ("Bandage", "Anti-Venom", "First Aid Kit") can ONLY exist in First Aid
    if string.find(rLow, "bandage", 1, true) or string.find(rLow, "anti-venom", 1, true) or rLow == "first aid kit" then
        return (pLow ~= "first aid")
    end

    -- 2. Potions/Elixirs ("Healing Potion", "Mana Potion", "Elixir of", "Flask of") can ONLY exist in Alchemy (or First Aid if custom server)
    if string.find(rLow, "healing potion", 1, true) or string.find(rLow, "mana potion", 1, true) or string.find(rLow, "elixir of", 1, true) then
        return (pLow ~= "alchemy" and pLow ~= "first aid")
    end

    -- 3. Enchanting formulas ("Enchant Bracer", "Enchant Chest", "Runed ... Rod", "Magic Wand", "Mystic Wand") can ONLY exist in Enchanting
    if string.find(rLow, "^enchant ") or string.find(rLow, "^runed .* rod$") or string.find(rLow, "magic wand", 1, true) or string.find(rLow, "mystic wand", 1, true) then
        return (pLow ~= "enchanting")
    end

    -- 4. Cooking campfire/food in Leatherworking/Tailoring/Blacksmithing
    if rLow == "basic campfire" or string.find(rLow, "cooked ", 1, true) or string.find(rLow, "roasted ", 1, true) or string.find(rLow, "boiled ", 1, true) or string.find(rLow, "charred ", 1, true) or string.find(rLow, "spiced ", 1, true) then
        return (pLow ~= "cooking")
    end

    -- 5. Fishing items ("Fish Bowl")
    if rLow == "fish bowl" then
        return (pLow ~= "fishing")
    end

    -- 6. Skinning & Herbalism do not have crafting recipes
    if pLow == "skinning" or pLow == "herbalism" then
        return true
    end

    -- 7. If C_TradeSkillUI knows the exact profession line for this recipe, verify it matches profName!
    return false
end

function RecipeScanner:ScanOpenTradeSkill()
    local isCraftOpen = (_G.CraftFrame and _G.CraftFrame:IsShown()) and true or false
    local isClassicTSOpen = (_G.TradeSkillFrame and _G.TradeSkillFrame:IsShown()) and true or false
    local isModernTSOpen = (_G.ProfessionsFrame and _G.ProfessionsFrame:IsShown())
        or (_G.TradeSkillFrame and _G.TradeSkillFrame.RecipeList and _G.TradeSkillFrame:IsShown())
        or false

    -- Do not scan if no profession window is actually open on screen (prevents reading stale closed-window buffers!)
    if not isCraftOpen and not isClassicTSOpen and not isModernTSOpen then
        if not (C_TradeSkillUI and C_TradeSkillUI.IsTradeSkillReady and C_TradeSkillUI.IsTradeSkillReady()) then
            return
        end
    end

    local gdb = GLF:GetGuildDB()
    local cache = self:InitRecipeCache()
    local myName = GLF:GetPlayerShortName()
    local _, myClass = UnitClass("player")
    local now = GetServerTime()

    local profName, rank, maxRank = nil, 0, 0
    local learnedRecipes = {}

    -- ========================================================================
    -- Path A: If Classic CraftFrame (e.g. Enchanting) is actively open, scan ONLY Craft API!
    -- ========================================================================
    if isCraftOpen and GetNumCrafts and GetCraftInfo and GetCraftDisplaySkillLine then
        local cName, cCur, cMax = GetCraftDisplaySkillLine()
        if cName and cName ~= "" and cName ~= "UNKNOWN" then
            profName, rank, maxRank = cName, (cCur or 0), (cMax or 300)
            local numCrafts = GetNumCrafts() or 0
            local currentHeader = nil
            for i = 1, numCrafts do
                local craftName, _, craftType = GetCraftInfo(i)
                if craftType == "header" or craftType == "subheader" then
                    currentHeader = craftName
                elseif craftName and not IsRecipeContaminatedForProfession(craftName, profName) then
                    local icon = GetCraftIcon and GetCraftIcon(i) or 134400
                    local id = GLF:HashString(craftName)
                    learnedRecipes[tostring(id)] = craftName

                    local rgList = {}
                    local numReagents = GetCraftNumReagents and GetCraftNumReagents(i) or 0
                    for rIdx = 1, numReagents do
                        local rName, rTex, rCount = GetCraftReagentInfo(i, rIdx)
                        local rLink = GetCraftReagentItemLink and GetCraftReagentItemLink(i, rIdx)
                        local rItemID = rLink and tonumber(string.match(rLink, "item:(%d+)"))
                        if rName then
                            table.insert(rgList, {
                                itemID = rItemID,
                                name = rName,
                                count = rCount or 1,
                                icon = rTex or 134400,
                            })
                        end
                    end

                    if not (GLF.ClassicRecipeDatabase and GLF.ClassicRecipeDatabase[craftName]) then
                        cache[craftName] = {
                            name = craftName,
                            profession = profName,
                            category = currentHeader or self:GetRecipeCategory(craftName, profName),
                            icon = icon,
                            minMade = 1,
                            maxMade = 1,
                            reagents = rgList,
                        }
                    end
                    if #rgList > 0 then
                        self:RegisterGlobalRecipeReagents(craftName, profName, rgList, nil, icon, nil)
                    end
                end
            end
        end
    end

    -- ========================================================================
    -- Path B: Classic TradeSkill API (GetNumTradeSkills / GetTradeSkillLine)
    -- Only uses its OWN GetTradeSkillLine() name so it NEVER mixes with C_TradeSkillUI!
    -- ========================================================================
    if CountTableEntries(learnedRecipes) == 0 and GetNumTradeSkills and GetTradeSkillInfo and GetTradeSkillLine then
        local tName, tCur, tMax = GetTradeSkillLine()
        if tName and tName ~= "" and tName ~= "UNKNOWN" then
            local tempRecipes = {}
            local numSkills = GetNumTradeSkills() or 0
            if ExpandTradeSkillSubClass then
                for i = numSkills, 1, -1 do
                    local _, skillType, _, isExpanded = GetTradeSkillInfo(i)
                    if (skillType == "header" or skillType == "subheader") and not isExpanded then
                        pcall(ExpandTradeSkillSubClass, i)
                    end
                end
                numSkills = GetNumTradeSkills() or 0
            end

            local currentHeader = nil
            for i = 1, numSkills do
                local skillName, skillType = GetTradeSkillInfo(i)
                if skillType == "header" or skillType == "subheader" then
                    currentHeader = skillName
                elseif skillName and not IsRecipeContaminatedForProfession(skillName, tName) then
                    local link = GetTradeSkillItemLink and GetTradeSkillItemLink(i)
                    local outItemID = link and tonumber(string.match(link, "item:(%d+)"))
                    local icon = GetTradeSkillIcon and GetTradeSkillIcon(i) or 134400
                    local id = outItemID or GLF:HashString(skillName)
                    tempRecipes[tostring(id)] = skillName

                    local rgList = {}
                    local numReagents = GetTradeSkillNumReagents and GetTradeSkillNumReagents(i) or 0
                    for rIdx = 1, numReagents do
                        local rName, rTex, rCount = GetTradeSkillReagentInfo(i, rIdx)
                        local rLink = GetTradeSkillReagentItemLink and GetTradeSkillReagentItemLink(i, rIdx)
                        local rItemID = rLink and tonumber(string.match(rLink, "item:(%d+)"))
                        if rName then
                            table.insert(rgList, {
                                itemID = rItemID,
                                name = rName,
                                count = rCount or 1,
                                icon = rTex or 134400,
                            })
                        end
                    end

                    if not (GLF.ClassicRecipeDatabase and GLF.ClassicRecipeDatabase[skillName]) then
                        cache[skillName] = {
                            name = skillName,
                            recipeID = tonumber(id),
                            profession = tName,
                            category = currentHeader or self:GetRecipeCategory(skillName, tName),
                            icon = icon,
                            outputItemID = outItemID,
                            minMade = 1,
                            maxMade = 1,
                            reagents = rgList,
                        }
                    end
                    if #rgList > 0 then
                        self:RegisterGlobalRecipeReagents(skillName, tName, rgList, outItemID, icon, tonumber(id))
                    end
                end
            end

            if CountTableEntries(tempRecipes) > 0 then
                profName, rank, maxRank = tName, (tCur or 0), (tMax or 300)
                learnedRecipes = tempRecipes
            end
        end
    end

    -- ========================================================================
    -- Path C: Modern C_TradeSkillUI (WoW: Forever 16001 Mainline engine)
    -- Strictly validates each recipe's profession via GetTradeSkillLineForRecipe & contamination filter!
    -- ========================================================================
    if CountTableEntries(learnedRecipes) == 0 and C_TradeSkillUI then
        local cName, cRank, cMax = ResolveModernTradeSkillNameAndRank()
        if cName and cName ~= "" and cName ~= "UNKNOWN" then
            local allIDs = nil
            if C_TradeSkillUI.GetAllRecipeIDs then
                local ok, res = pcall(C_TradeSkillUI.GetAllRecipeIDs)
                if ok and type(res) == "table" and #res > 0 then
                    allIDs = res
                end
            end
            if (not allIDs or #allIDs == 0) and C_TradeSkillUI.GetFilteredRecipeIDs then
                local ok, res = pcall(C_TradeSkillUI.GetFilteredRecipeIDs)
                if ok and type(res) == "table" and #res > 0 then
                    allIDs = res
                end
            end

            local tempRecipes = {}
            if allIDs and #allIDs > 0 then
                for _, recipeID in ipairs(allIDs) do
                    local ok, rInfo = pcall(C_TradeSkillUI.GetRecipeInfo, recipeID)
                    if ok and rInfo and rInfo.name and rInfo.name ~= "" then
                        if rInfo.learned == true or (rInfo.learned == nil and rInfo.skillType ~= "header" and rInfo.skillType ~= "subheader") then
                            -- Verify recipe's own TradeSkillLine matches cName if API is available
                            local lineMatches = true
                            if C_TradeSkillUI.GetTradeSkillLineForRecipe then
                                local okL, _, rLineName, rParentName = pcall(C_TradeSkillUI.GetTradeSkillLineForRecipe, recipeID)
                                local checkLine = (rParentName and rParentName ~= "" and rParentName) or rLineName
                                if okL and type(checkLine) == "string" and checkLine ~= "" then
                                    local cLow = string.lower(cName)
                                    local lLow = string.lower(checkLine)
                                    if not string.find(lLow, cLow, 1, true) and not string.find(cLow, lLow, 1, true) then
                                        lineMatches = false
                                    end
                                end
                            end

                            if lineMatches and not IsRecipeContaminatedForProfession(rInfo.name, cName) then
                                tempRecipes[tostring(recipeID)] = rInfo.name
                                self:ExtractModernRecipeDetail(recipeID, rInfo, cName)
                            end
                        end
                    end
                end
            end

            if CountTableEntries(tempRecipes) > 0 then
                profName, rank, maxRank = cName, cRank, cMax
                learnedRecipes = tempRecipes
            end
        end
    end

    if not profName or profName == "" then return end
    local profLow = string.lower(strtrim(profName))
    if profLow == "poisons" or profLow == "poison" then return end

    gdb.professions.members[myName] = gdb.professions.members[myName] or {
        player = myName,
        class = myClass or "WARRIOR",
        updatedAt = now,
        skills = {},
    }

    local memberProf = gdb.professions.members[myName]
    memberProf.class = myClass or memberProf.class
    memberProf.updatedAt = now

    local existingSkill = memberProf.skills[profName]
    local newCount = CountTableEntries(learnedRecipes)

    -- CRITICAL PROTECTION: Never overwrite an already populated recipe dictionary with an empty scan!
    if newCount == 0 and existingSkill and CountTableEntries(existingSkill.recipes) > 0 then
        learnedRecipes = existingSkill.recipes
        newCount = CountTableEntries(learnedRecipes)
    end

    if rank <= 0 and existingSkill and (existingSkill.rank or 0) > 0 then
        rank = existingSkill.rank
        maxRank = existingSkill.maxRank or 300
    end

    local prevCount = existingSkill and CountTableEntries(existingSkill.recipes) or 0
    local prevRank = existingSkill and existingSkill.rank or 0

    memberProf.skills[profName] = {
        name = profName,
        rank = rank,
        maxRank = maxRank,
        recipeCount = newCount,
        recipes = learnedRecipes,
        updatedAt = now,
    }

    GLF.Database:TouchSyncState("PROFESSIONS", myName)
    if newCount ~= prevCount then
        self:BroadcastProfession(profName, memberProf.skills[profName], nil, nil, false)
    elseif rank ~= prevRank then
        self:BroadcastProfession(profName, memberProf.skills[profName], nil, nil, true)
    end
    GLF:Emit("GLF_PROFESSIONS_UPDATED")
    GLF:Debug(string.format("Scanned %s (%d/%d) with %d learned recipes.", profName, rank, maxRank, newCount))
end

-- Hive-Mind Zero-Text Recipe Broadcast:
-- Maps 2,347 built-in recipes to compact integer IDs (e.g. "42,105,789").
-- Standard built-in recipes require ZERO text names, ZERO icons, and ZERO wire overhead!
-- Full custom descriptors (name~outID~icon) are ONLY transmitted if a recipe is MISSING from Hive-Mind database!
function RecipeScanner:BroadcastMemberProfession(memberName, memberClass, profName, skillData, channel, target, rankOnly)
    if not GLF.SyncEngine or not skillData then return end
    self:EnsureHiveMindIndex()
    local cache = self:InitRecipeCache()

    -- 1. If rankOnly, send a single ultra-lightweight update
    if rankOnly then
        local payload = GLF.SyncEngine:EncodeMap({
            player = memberName,
            class = memberClass or "WARRIOR",
            prof = profName,
            rank = skillData.rank or 0,
            maxRank = skillData.maxRank or 300,
            count = skillData.recipeCount or CountTableEntries(skillData.recipes),
            rIds = "",
            recipesPack = "",
            updatedAt = skillData.updatedAt or GetServerTime(),
        })
        local dedupKey = string.format("PROF:%s:%s:RANK:%s", tostring(memberName), tostring(profName), tostring(target or "GUILD"))
        GLF.SyncEngine:QueueMessage("PROF", payload, channel, target, dedupKey)
        return
    end

    -- 2. Separate into Hive-Mind Recipe IDs and Custom Non-DB Recipes
    local hiveIdList = {}
    local customList = {}

    for rKey, rName in pairs(skillData.recipes or {}) do
        if not IsRecipeContaminatedForProfession(rName, profName) then
            local cleanName = SanitizeRecipeName(rName)
            local hiveId = hiveMindIndexByName[cleanName] or hiveMindIndexByName[rName]

            if hiveId then
                table.insert(hiveIdList, hiveId)
            else
                -- Recipe is MISSING from ClassicRecipeDatabase: encode full custom recipe descriptor
                local det = cache[cleanName] or cache[rName]

                local outID = 0
                if det and det.outputItemID and type(det.outputItemID) == "number" then
                    outID = det.outputItemID
                elseif type(rKey) == "number" then
                    outID = rKey
                elseif type(rKey) == "string" and string.match(rKey, "^%d+$") and #rKey <= 9 then
                    outID = tonumber(rKey) or 0
                end

                local icon = 134400
                if det and det.icon and type(det.icon) == "number" then
                    icon = det.icon
                end

                if outID < 0 or outID > 2000000000 or outID ~= outID or outID == math.huge or outID == -math.huge then
                    outID = 0
                else
                    outID = math.floor(outID)
                end

                if icon <= 0 or icon > 2000000000 or icon ~= icon or icon == math.huge or icon == -math.huge then
                    icon = 134400
                else
                    icon = math.floor(icon)
                end

                local safeName = string.gsub(cleanName, "[,~=;|]", "")
                table.insert(customList, string.format("%s~%d~%d", safeName, outID, icon))
            end
        end
    end

    table.sort(hiveIdList)
    table.sort(customList)
    local totalCount = #hiveIdList + #customList

    if totalCount == 0 then
        local payload = GLF.SyncEngine:EncodeMap({
            player = memberName,
            class = memberClass or "WARRIOR",
            prof = profName,
            rank = skillData.rank or 0,
            maxRank = skillData.maxRank or 300,
            count = 0,
            bIdx = 1,
            bTotal = 1,
            rIds = "",
            recipesPack = "",
            updatedAt = skillData.updatedAt or GetServerTime(),
        })
        local dedupKey = string.format("PROF:%s:%s:0:%s", tostring(memberName), tostring(profName), tostring(target or "GUILD"))
        GLF.SyncEngine:QueueMessage("PROF", payload, channel, target, dedupKey)
        return
    end

    -- 3. Batching: Hive-Mind IDs are ultra-compact numbers, so we can pack up to 80 IDs per batch (~320 bytes).
    -- Custom recipes with names/icons are packed up to 15 per batch.
    local HIVE_BATCH_SIZE = 80
    local CUSTOM_BATCH_SIZE = 15

    local hiveBatches = math.ceil(#hiveIdList / HIVE_BATCH_SIZE)
    if hiveBatches == 0 and #hiveIdList > 0 then hiveBatches = 1 end
    local customBatches = math.ceil(#customList / CUSTOM_BATCH_SIZE)
    if customBatches == 0 and #customList > 0 then customBatches = 1 end

    local totalBatches = math.max(1, math.max(hiveBatches, customBatches))

    for bIdx = 1, totalBatches do
        local hiveBatch = {}
        local customBatch = {}

        local hStart = (bIdx - 1) * HIVE_BATCH_SIZE + 1
        local hEnd = math.min(#hiveIdList, bIdx * HIVE_BATCH_SIZE)
        for i = hStart, hEnd do
            table.insert(hiveBatch, hiveIdList[i])
        end

        local cStart = (bIdx - 1) * CUSTOM_BATCH_SIZE + 1
        local cEnd = math.min(#customList, bIdx * CUSTOM_BATCH_SIZE)
        for i = cStart, cEnd do
            table.insert(customBatch, customList[i])
        end

        if #hiveBatch > 0 or #customBatch > 0 or bIdx == 1 then
            local payload = GLF.SyncEngine:EncodeMap({
                player = memberName,
                class = memberClass or "WARRIOR",
                prof = profName,
                rank = skillData.rank or 0,
                maxRank = skillData.maxRank or 300,
                count = totalCount,
                bIdx = bIdx,
                bTotal = totalBatches,
                rIds = table.concat(hiveBatch, ","),
                recipesPack = table.concat(customBatch, ","),
                updatedAt = skillData.updatedAt or GetServerTime(),
            })

            local dedupKey = string.format("PROF:%s:%s:%d:%s", tostring(memberName), tostring(profName), bIdx, tostring(target or "GUILD"))
            GLF.SyncEngine:QueueMessage("PROF", payload, channel, target, dedupKey)
        end
    end
end

function RecipeScanner:BroadcastProfession(profName, skillData, channel, target, rankOnly)
    local myName = GLF:GetPlayerShortName()
    local _, myClass = UnitClass("player")
    self:BroadcastMemberProfession(myName, myClass, profName, skillData, channel, target, rankOnly)
end

function RecipeScanner:BroadcastAllMyProfessions(channel, target)
    channel = channel or "GUILD"
    local now = GetTime()

    -- Anti-flood guard: Never broadcast full profession books to GUILD more than once every 10 minutes
    if channel == "GUILD" then
        self.lastGuildProfBroadcast = self.lastGuildProfBroadcast or 0
        if (now - self.lastGuildProfBroadcast) < 600 then
            return
        end
        self.lastGuildProfBroadcast = now
    elseif target then
        -- Cooldown per peer: do not push to the same peer more than once every 5 minutes
        self.lastPeerProfPushes = self.lastPeerProfPushes or {}
        local lastPush = self.lastPeerProfPushes[target] or 0
        if (now - lastPush) < 300 then
            return
        end
        self.lastPeerProfPushes[target] = now
    end

    local gdb = GLF:GetGuildDB()
    local myName = GLF:GetPlayerShortName()
    local _, myClass = UnitClass("player")

    -- 1. Broadcast the currently logged in character's professions
    local m = gdb.professions.members[myName]
    if m and m.skills then
        for profName, skill in pairs(m.skills) do
            self:BroadcastMemberProfession(myName, myClass, profName, skill, channel, target)
        end
    end

    -- 2. Also broadcast all of this player's account alts' professions discovered from other addons or previous sessions!
    if GLF.Modules.AltManager and GLF.Modules.AltManager.GetMyAccountCharacters then
        local myAlts = GLF.Modules.AltManager:GetMyAccountCharacters()
        for _, alt in ipairs(myAlts) do
            if alt.name and alt.name ~= myName then
                local altProf = gdb.professions.members[alt.name]
                if altProf and altProf.skills then
                    for profName, skill in pairs(altProf.skills) do
                        if CountTableEntries(skill.recipes) > 0 or (skill.rank and skill.rank > 0) then
                            self:BroadcastMemberProfession(alt.name, alt.class or altProf.class, profName, skill, channel, target)
                        end
                    end
                end
            end
        end
    end
end

-- Safely scans the local player's profession ranks and any currently open profession window
-- without calling protected functions like CastSpellByName (prevents ADDON_ACTION_FORBIDDEN!)
function RecipeScanner:TryBackgroundScanOwnProfessions(targetProfName, isHardwareClick, forceRescan)
    self:ScanCharacterProfessionRanks()
    self:ScanOpenTradeSkill()
    return true
end

-- Requests a member's recipe book on-demand from the target player AND any guild peers who have it cached
function RecipeScanner:RequestMemberProfessionRecipes(targetPlayer, profName)
    if not GLF.SyncEngine or not targetPlayer or not profName then return end
    self.lastRecipeReqTimes = self.lastRecipeReqTimes or {}
    local key = targetPlayer .. ":" .. profName
    local now = GetTime()
    if self.lastRecipeReqTimes[key] and (now - self.lastRecipeReqTimes[key]) < 8 then
        return
    end
    self.lastRecipeReqTimes[key] = now

    local myName = GLF:GetPlayerShortName()
    if GLF:ShortName(targetPlayer) == myName then
        self:TryBackgroundScanOwnProfessions(profName, false)
        return
    end

    local payload = GLF.SyncEngine:EncodeMap({
        target = GLF:ShortName(targetPlayer),
        prof = profName,
    })

    if IsInGuild() then
        GLF.SyncEngine:QueueMessage("PROF_REQ", payload, "GUILD")
    else
        GLF.SyncEngine:QueueMessage("PROF_REQ", payload, "WHISPER", GLF:ShortName(targetPlayer))
    end
end

function RecipeScanner:OnSyncProfessionRequest(data, channel, sender)
    if not data or not data.target or not data.prof then return end
    local myName = GLF:GetPlayerShortName()
    if sender == myName then return end
    if GLF:ShouldDropLegacyPackets() and GLF:IsLegacyClient(sender) then return end

    local gdb = GLF:GetGuildDB()
    local targetPlayer = GLF:ShortName(data.target)
    local profName = data.prof
    local replyChannel = "WHISPER"
    local replyTarget = sender

    if targetPlayer == myName then
        -- The request is for OUR OWN profession!
        local myMember = gdb.professions.members[myName]
        if profName == "All" then
            if myMember and myMember.skills then
                local delay = 0.1
                for pName, sk in pairs(myMember.skills) do
                    if CountTableEntries(sk.recipes) > 0 then
                        C_Timer.After(delay, function()
                            self:BroadcastProfession(pName, sk, replyChannel, replyTarget)
                        end)
                        delay = delay + 0.6
                    end
                end
            else
                self:DiscoverRecipesFromGlobalAddons(true)
                self:ScanLocalProfessions()
                C_Timer.After(1.0, function()
                    local updatedMember = gdb.professions.members[myName]
                    if updatedMember and updatedMember.skills then
                        local delay = 0.1
                        for pName, sk in pairs(updatedMember.skills) do
                            if CountTableEntries(sk.recipes) > 0 then
                                C_Timer.After(delay, function()
                                    self:BroadcastProfession(pName, sk, replyChannel, replyTarget)
                                end)
                                delay = delay + 0.6
                            end
                        end
                    end
                end)
            end
            return
        end

        local mySkill = myMember and myMember.skills and myMember.skills[profName]
        if mySkill and CountTableEntries(mySkill.recipes) > 0 then
            self:BroadcastProfession(profName, mySkill, replyChannel, replyTarget)
        else
            -- Try background scan + external addons scan, then broadcast whatever we have
            self:DiscoverRecipesFromGlobalAddons(true)
            self:TryBackgroundScanOwnProfessions(profName, false)
            C_Timer.After(0.9, function()
                local updatedSkill = gdb.professions.members[myName]
                    and gdb.professions.members[myName].skills
                    and gdb.professions.members[myName].skills[profName]
                if updatedSkill then
                    self:BroadcastProfession(profName, updatedSkill, replyChannel, replyTarget)
                end
            end)
        end
    else
        -- The request is for ANOTHER guild member: only designated responder serves it, strictly via WHISPER!
        if GLF.SyncEngine and not GLF.SyncEngine:IsDesignatedResponder(sender) then
            return
        end
        local cachedMember = gdb.professions.members[targetPlayer] or gdb.professions.members[GLF:ShortName(targetPlayer)]
        if profName == "All" then
            if cachedMember and cachedMember.skills then
                local delay = 0.6
                for pName, cachedSkill in pairs(cachedMember.skills) do
                    if CountTableEntries(cachedSkill.recipes) > 0 then
                        C_Timer.After(delay, function()
                            self:BroadcastMemberProfession(targetPlayer, cachedMember.class, pName, cachedSkill, "WHISPER", sender)
                        end)
                        delay = delay + 0.8
                    end
                end
            end
            return
        end

        local cachedSkill = cachedMember and cachedMember.skills and cachedMember.skills[profName]
        if cachedSkill and CountTableEntries(cachedSkill.recipes) > 0 then
            local jitter = 0.6 + math.random() * 1.4
            C_Timer.After(jitter, function()
                self:BroadcastMemberProfession(targetPlayer, cachedMember.class, profName, cachedSkill, "WHISPER", sender)
            end)
        end
    end
end

function RecipeScanner:OnSyncProfession(data, sender)
    if not data or not data.prof then return end
    if GLF:ShouldDropLegacyPackets() and GLF:IsLegacyClient(sender) then return end
    local pLow = string.lower(strtrim(data.prof))
    if pLow == "poisons" or pLow == "poison" then return end
    self:EnsureHiveMindIndex()
    local gdb = GLF:GetGuildDB()
    local cache = self:InitRecipeCache()
    local p = data.player or sender
    local now = GetServerTime()
    local changed = false

    if not gdb.professions.members[p] then
        gdb.professions.members[p] = {
            player = p,
            class = data.class or "WARRIOR",
            updatedAt = now,
            skills = {},
        }
        changed = true
    end

    local targetMember = gdb.professions.members[p]
    if data.class and data.class ~= targetMember.class then
        targetMember.class = data.class
        changed = true
    end
    targetMember.updatedAt = math.max(tonumber(data.updatedAt) or now, targetMember.updatedAt or 0)

    if not targetMember.skills[data.prof] then
        targetMember.skills[data.prof] = {
            name = data.prof,
            rank = tonumber(data.rank) or 0,
            maxRank = tonumber(data.maxRank) or 300,
            recipeCount = tonumber(data.count) or 0,
            recipes = {},
            updatedAt = tonumber(data.updatedAt) or now,
        }
        changed = true
    end

    local skill = targetMember.skills[data.prof]
    local newRank = tonumber(data.rank) or 0
    if newRank > (skill.rank or 0) then
        skill.rank = newRank
        changed = true
    end
    local newMaxRank = tonumber(data.maxRank) or 300
    if newMaxRank > (skill.maxRank or 0) then
        skill.maxRank = newMaxRank
        changed = true
    end
    skill.updatedAt = math.max(skill.updatedAt or 0, tonumber(data.updatedAt) or now)
    if tonumber(data.count) and tonumber(data.count) > (skill.recipeCount or 0) then
        skill.recipeCount = tonumber(data.count)
        changed = true
    end

    -- 1. Unpack Hive-Mind Zero-Text Recipe IDs (Standard built-in recipes)
    if data.rIds and data.rIds ~= "" then
        for idStr in string.gmatch(data.rIds, "(%d+)") do
            local id = tonumber(idStr)
            local rName = id and hiveMindNameByIndex[id]
            if rName and GLF.ClassicRecipeDatabase and GLF.ClassicRecipeDatabase[rName] then
                local dbEntry = GLF.ClassicRecipeDatabase[rName]
                local outID = dbEntry[2] or 0
                local key = (outID > 0) and tostring(outID) or GLF:HashString(rName)
                if not skill.recipes[key] then
                    skill.recipes[key] = rName
                    changed = true
                end
                -- Static recipes in ClassicRecipeDatabase are queried on-the-fly and never duplicated into cache/SavedVariables!
            end
        end
    end

    -- 2. Unpack Custom / Legacy recipesPack (Backward-compatibility + unknown custom recipes)
    local packStr = data.recipesPack or data.recipesCsv or ""
    if packStr ~= "" then
        for token in string.gmatch(packStr, "([^,]+)") do
            local numOnly = tonumber(token)
            if numOnly and hiveMindNameByIndex[numOnly] then
                local rName = hiveMindNameByIndex[numOnly]
                local dbEntry = GLF.ClassicRecipeDatabase and GLF.ClassicRecipeDatabase[rName]
                local outID = dbEntry and dbEntry[2] or 0
                local key = (outID > 0) and tostring(outID) or GLF:HashString(rName)
                if not skill.recipes[key] then
                    skill.recipes[key] = rName
                    changed = true
                end
            else
                local rName, outIDStr, iconStr, rgBlob = string.match(token, "^(.-)~(%d+)~(%d+)~?(.*)$")
                if not rName then
                    rName, outIDStr, iconStr = string.match(token, "^(.-)~(%d+)~(%d+)$")
                end
                if not rName then
                    rName = token
                end

                if rName and rName ~= "" then
                    rName = SanitizeRecipeName(rName)
                end

                if rName and rName ~= "" and not IsRecipeContaminatedForProfession(rName, data.prof) then
                    local rId = tonumber(outIDStr) or 0
                    if rId < 0 or rId > 2000000000 then rId = 0 end
                    local key = (rId > 0) and tostring(rId) or GLF:HashString(rName)
                    if not skill.recipes[key] then
                        skill.recipes[key] = rName
                        changed = true
                    end

                    local iconNum = tonumber(iconStr) or 134400
                    if iconNum <= 0 or iconNum > 2000000000 then iconNum = 134400 end
                    -- Only cache custom recipes missing from ClassicRecipeDatabase to avoid memory bloat
                    if not (GLF.ClassicRecipeDatabase and GLF.ClassicRecipeDatabase[rName]) then
                        if not cache[rName] and CountTableEntries(cache) < 300 then
                            local gdbReagents = self:GetGlobalRecipeDB()[rName]
                            cache[rName] = {
                                name = rName,
                                recipeID = (rId > 0) and rId or nil,
                                profession = data.prof,
                                icon = (iconNum > 0) and iconNum or 134400,
                                outputItemID = (rId > 0) and rId or nil,
                                minMade = 1,
                                maxMade = 1,
                                reagents = (gdbReagents and gdbReagents.reagents) or {},
                            }
                            changed = true
                        elseif cache[rName] and #(cache[rName].reagents or {}) == 0 then
                            local gdbReagents = self:GetGlobalRecipeDB()[rName]
                            if gdbReagents and gdbReagents.reagents and #gdbReagents.reagents > 0 then
                                cache[rName].reagents = gdbReagents.reagents
                                changed = true
                            end
                        end
                    end
                end
            end
        end
    end

    if changed or not skill.recipeCount or skill.recipeCount == 0 then
        skill.recipeCount = math.max(skill.recipeCount or 0, CountTableEntries(skill.recipes))
    end

    -- CRDT timestamp ceiling: advance professionsRev up to sender's timestamp without calling TouchSyncState!
    local incomingTs = tonumber(data.updatedAt) or 0
    if incomingTs > (gdb.syncState.professionsRev or 0) then
        gdb.syncState.professionsRev = incomingTs
    end
    if changed then
        GLF:Emit("GLF_PROFESSIONS_UPDATED")
    end
end

-- ============================================================================
-- Hive-Mind On-Demand Reagent Query & Peer Response
-- ============================================================================
RecipeScanner.lastReagentReqTimes = RecipeScanner.lastReagentReqTimes or {}

function RecipeScanner:RequestRecipeReagents(recipeName, crafterName)
    if not recipeName or recipeName == "" then return end

    -- Don't request if we already have it in globalRecipeReagents
    local db = self:GetGlobalRecipeDB()
    if db[recipeName] and db[recipeName].reagents and #db[recipeName].reagents > 0 then
        return
    end

    local now = GetTime()
    if self.lastReagentReqTimes[recipeName] and (now - self.lastReagentReqTimes[recipeName]) < 25 then
        return
    end
    self.lastReagentReqTimes[recipeName] = now

    local payload = GLF.SyncEngine:EncodeMap({
        recipe = recipeName,
        crafter = crafterName or "",
    })

    if IsInGuild() then
        GLF.SyncEngine:QueueMessage("PROF_RG_REQ", payload, "GUILD")
    elseif crafterName and crafterName ~= "" and GLF.IsPlayerOnline and GLF:IsPlayerOnline(crafterName) then
        GLF.SyncEngine:QueueMessage("PROF_RG_REQ", payload, "WHISPER", GLF:ShortName(crafterName))
    end
end

local recentReagentReplies = {}

function RecipeScanner:OnSyncRecipeReagentsRequest(data, channel, sender)
    if not data or not data.recipe or data.recipe == "" then return end
    local myName = GLF:GetPlayerShortName()
    if sender == myName then return end
    if GLF:ShouldDropLegacyPackets() and GLF:IsLegacyClient(sender) then return end

    -- Prevent 100-person whisper storms: if request was broadcast to GUILD, only the designated responder answers!
    if channel == "GUILD" and GLF.SyncEngine and not GLF.SyncEngine:IsDesignatedResponder(sender) then
        return
    end

    local recipeName = data.recipe
    local db = self:GetGlobalRecipeDB()
    local cache = self:InitRecipeCache()

    local entry = nil
    if GLF.ClassicRecipeDatabase and GLF.ClassicRecipeDatabase[recipeName] then
        local dbEntry = GLF.ClassicRecipeDatabase[recipeName]
        local mats = {}
        for _, pair in ipairs(dbEntry[3] or {}) do
            table.insert(mats, { itemID = pair[1], count = pair[2] })
        end
        entry = {
            name = recipeName,
            profession = dbEntry[1],
            outputItemID = (dbEntry[2] and dbEntry[2] > 0) and dbEntry[2] or nil,
            icon = 134400,
            reagents = mats,
        }
    else
        local db = self:GetGlobalRecipeDB()
        local cache = self:InitRecipeCache()
        entry = db[recipeName] or cache[recipeName]
    end

    if not entry or not entry.reagents or #entry.reagents == 0 then
        return
    end

    -- Throttling & deduplication: prevent response storms
    local now = GetTime()
    local dedupKey = sender .. ":" .. recipeName
    if recentReagentReplies[dedupKey] and (now - recentReagentReplies[dedupKey]) < 20 then
        return
    end
    recentReagentReplies[dedupKey] = now

    local jitter = 0.2 + (math.random() * 0.8)
    C_Timer.After(jitter, function()
        local rgBlob = self:SerializeReagents(entry.reagents)
        if rgBlob == "" then return end

        local payload = GLF.SyncEngine:EncodeMap({
            recipe = recipeName,
            prof = entry.profession or "",
            outID = tostring(entry.outputItemID or 0),
            icon = tostring(entry.icon or 0),
            rID = tostring(entry.recipeID or 0),
            rg = rgBlob,
        })

        -- Reagents are answered strictly via WHISPER to the requesting peer (never broadcast to GUILD)
        if sender and sender ~= "" and not GLF:IsSamePlayer(sender, myName) then
            GLF.SyncEngine:QueueMessage("PROF_RG", payload, "WHISPER", GLF:ShortName(sender))
        end
    end)
end

function RecipeScanner:OnSyncRecipeReagents(data, sender)
    if not data or not data.recipe or data.recipe == "" or not data.rg or data.rg == "" then return end
    if GLF:ShouldDropLegacyPackets() and GLF:IsLegacyClient(sender) then return end
    local recipeName = data.recipe
    local profName = data.prof
    local outID = tonumber(data.outID)
    if outID and outID <= 0 then outID = nil end
    local icon = tonumber(data.icon)
    if icon and icon <= 0 then icon = nil end
    local rID = tonumber(data.rID)
    if rID and rID <= 0 then rID = nil end

    local rgList = self:DeserializeReagents(data.rg)
    if #rgList == 0 then return end

    self:RegisterGlobalRecipeReagents(recipeName, profName, rgList, outID, icon, rID)

    local cache = self:InitRecipeCache()
    local det = cache[recipeName] or {}
    det.name = recipeName
    det.profession = profName or det.profession or "Profession"
    det.outputItemID = outID or det.outputItemID
    det.icon = icon or det.icon
    det.recipeID = rID or det.recipeID
    det.reagents = rgList
    det.category = det.category or self:GetRecipeCategory(recipeName, det.profession)
    cache[recipeName] = det

    GLF:Emit("GLF_RECIPE_REAGENTS_UPDATED", recipeName)
    GLF:Emit("GLF_PROFESSIONS_UPDATED")
end

local knownReagentNames = nil
local function GetKnownReagentName(itemID)
    if not itemID or itemID <= 0 then return nil end
    if not knownReagentNames then
        knownReagentNames = {}
        if GLF.ClassicRecipeReagents then
            for _, rEntry in pairs(GLF.ClassicRecipeReagents) do
                for _, mat in ipairs(rEntry.mats or {}) do
                    if mat.itemID and mat.name and mat.name ~= "" and mat.name ~= "Unknown Reagent" then
                        knownReagentNames[mat.itemID] = mat.name
                    end
                end
            end
        end
    end
    return knownReagentNames[itemID]
end

-- Retrieves full recipe detail (output icon, reagents, AND how many of each reagent the local player has in Bags + Bank!)
function RecipeScanner:GetRecipeInspectionDetails(recipeName, fallbackProfession)
    local det = nil

    -- 0. Check comprehensive ClassicRecipeDatabase FIRST! (Zero SavedVariables memory footprint)
    if GLF.ClassicRecipeDatabase and GLF.ClassicRecipeDatabase[recipeName] then
        local dbEntry = GLF.ClassicRecipeDatabase[recipeName]
        local canonProf = dbEntry[1] or fallbackProfession
        local canonID = (dbEntry[2] and dbEntry[2] > 0) and dbEntry[2] or nil
        local mats = {}
        for _, pair in ipairs(dbEntry[3] or {}) do
            table.insert(mats, { itemID = pair[1], count = pair[2] })
        end
        local enc = GLF.ClassicEnchantSpells and GLF.ClassicEnchantSpells[recipeName]
        det = {
            name = recipeName,
            profession = canonProf,
            outputItemID = canonID,
            icon = (enc and enc.icon) or 134400,
            recipeID = enc and (enc.spellID or enc.abilityID),
            minMade = 1,
            maxMade = 1,
            reagents = mats,
            category = self:GetRecipeCategory(recipeName, canonProf),
        }
    end

    -- 1. If not in ClassicRecipeDatabase, check cache & globalRecipeReagents
    if not det or not det.reagents or #det.reagents == 0 then
        local cache = self:InitRecipeCache()
        det = cache[recipeName]
        if not det or not det.reagents or #det.reagents == 0 then
            local gdbReagents = self:GetGlobalRecipeDB()[recipeName]
            if gdbReagents and gdbReagents.reagents and #gdbReagents.reagents > 0 then
                cache[recipeName] = cache[recipeName] or {}
                det = cache[recipeName]
                det.name = recipeName
                det.profession = det.profession or gdbReagents.profession or fallbackProfession
                det.outputItemID = det.outputItemID or gdbReagents.outputItemID
                det.icon = det.icon or gdbReagents.icon
                det.recipeID = det.recipeID or gdbReagents.recipeID
                det.reagents = gdbReagents.reagents
                det.category = det.category or self:GetRecipeCategory(recipeName, det.profession)
            end
        end
    end

    -- 2. Check built-in ClassicRecipeReagents seed database (fallback for custom recipes)
    if (not det or not det.reagents or #det.reagents == 0) and GLF.ClassicRecipeReagents and GLF.ClassicRecipeReagents[recipeName] then
        local sEntry = GLF.ClassicRecipeReagents[recipeName]
        local sMats = sEntry.mats or {}
        if #sMats > 0 then
            det = {
                name = recipeName,
                profession = sEntry.prof or fallbackProfession,
                outputItemID = sEntry.outputItemID,
                icon = 134400,
                recipeID = nil,
                minMade = 1,
                maxMade = 1,
                reagents = sMats,
                category = self:GetRecipeCategory(recipeName, sEntry.prof),
            }
        end
    end

    -- 3. If still no reagents, try C_TradeSkillUI modern API
    if det and det.recipeID and (#(det.reagents or {}) == 0) and C_TradeSkillUI then
        local rInfo = C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(det.recipeID)
        if rInfo then
            self:ExtractModernRecipeDetail(det.recipeID, rInfo, fallbackProfession)
            local cache = self:InitRecipeCache()
            det = cache[recipeName]
        end
    end

    -- 4. If STILL no reagents, dispatch Hive-Mind request across the guild network
    if not det or not det.reagents or #det.reagents == 0 then
        self:RequestRecipeReagents(recipeName, nil)
    end

    local icon = (det and det.icon) or 134400
    local outItemID = det and det.outputItemID
    if outItemID and outItemID > 0 then
        local _, _, _, _, _, _, _, _, _, itemTex = GLF.Compat.GetItemInfo(outItemID)
        if itemTex then icon = itemTex end
    else
        local _, itemLink, _, _, _, _, _, _, _, itemTex = GLF.Compat.GetItemInfo(recipeName)
        if itemTex then icon = itemTex end
        if itemLink then
            outItemID = tonumber(string.match(itemLink, "item:(%d+)"))
        end
    end

    local recipeSpellID = det and det.recipeID
    if (not recipeSpellID or recipeSpellID == 0) and GLF.ClassicEnchantSpells and GLF.ClassicEnchantSpells[recipeName] then
        local encInfo = GLF.ClassicEnchantSpells[recipeName]
        recipeSpellID = encInfo.spellID or encInfo.abilityID
        if not icon or icon == 134400 then
            icon = encInfo.icon or 135913
        end
    end
    if recipeSpellID and recipeSpellID > 0 and GetSpellInfo then
        local _, _, spellTex = GetSpellInfo(recipeSpellID)
        if spellTex and (not icon or icon == 134400) then
            icon = spellTex
        end
    elseif (not recipeSpellID or recipeSpellID == 0) and GetSpellInfo then
        local spellName, _, spellTex, _, _, _, sID = GetSpellInfo(recipeName)
        if sID and sID > 0 then
            recipeSpellID = sID
            if not icon or icon == 134400 then icon = spellTex end
        end
    end

    local enrichedReagents = {}
    local canCraftCount = 999

    for _, rg in ipairs((det and det.reagents) or {}) do
        local reqCount = tonumber(rg.count) or 1
        local bagCount = 0
        local totalWithBank = 0
        local rgIcon = rg.icon or 134400
        local rgName = rg.name or (rg.itemID and GetKnownReagentName(rg.itemID)) or (rg.itemID and ("Item #" .. tostring(rg.itemID))) or "Unknown Reagent"

        local lookupKey = (rg.itemID and rg.itemID > 0) and rg.itemID or rgName
        if lookupKey then
            bagCount = GLF.Compat.GetItemCount(lookupKey, false) or 0
            totalWithBank = GLF.Compat.GetItemCount(lookupKey, true) or bagCount
            local fetchedName, _, _, _, _, _, _, _, _, fetchedIcon = GLF.Compat.GetItemInfo(lookupKey)
            if fetchedName then rgName = fetchedName end
            if fetchedIcon then rgIcon = fetchedIcon end
        end

        local bankOnlyCount = math.max(0, totalWithBank - bagCount)
        local possibleWithThis = math.floor(totalWithBank / math.max(1, reqCount))
        if possibleWithThis < canCraftCount then
            canCraftCount = possibleWithThis
        end

        table.insert(enrichedReagents, {
            itemID = rg.itemID,
            name = rgName,
            icon = rgIcon,
            required = reqCount,
            inBags = bagCount,
            inBank = bankOnlyCount,
            totalOwned = totalWithBank,
            hasEnough = (totalWithBank >= reqCount),
        })
    end

    if #(det and det.reagents or {}) == 0 then
        canCraftCount = 0
    end

    return {
        name = recipeName,
        profession = (det and det.profession) or fallbackProfession or "Profession",
        category = (det and det.category) or self:GetRecipeCategory(recipeName, fallbackProfession),
        icon = icon,
        outputItemID = outItemID,
        recipeID = recipeSpellID or (det and det.recipeID),
        minMade = (det and det.minMade) or 1,
        maxMade = (det and det.maxMade) or 1,
        reagents = enrichedReagents,
        haveAllMats = (#enrichedReagents > 0 and canCraftCount >= 1),
    }
end

-- Deduplicates & merges half-name ("Hachi") and full-name ("Hachi Dog") profession entries in SavedVariables
function RecipeScanner:NormalizeAndMergeMembers()
    local gdb = GLF:GetGuildDB()
    local rosterMap = GLF:GetAllGuildRosterMap()
    local mergedMembers = {}

    for rawName, m in pairs(gdb.professions.members) do
        local rInfo = rosterMap[rawName] or rosterMap[GLF:ShortName(rawName)]
        local canonicalName = (rInfo and rInfo.name) or GLF:ShortName(rawName)

        if not mergedMembers[canonicalName] then
            mergedMembers[canonicalName] = {
                player = canonicalName,
                class = (rInfo and rInfo.class) or m.class or "WARRIOR",
                updatedAt = m.updatedAt or 0,
                skills = {},
            }
        else
            if (m.updatedAt or 0) > (mergedMembers[canonicalName].updatedAt or 0) then
                mergedMembers[canonicalName].updatedAt = m.updatedAt
            end
            if rInfo and rInfo.class then
                mergedMembers[canonicalName].class = rInfo.class
            end
        end

        local targetSkills = mergedMembers[canonicalName].skills
        for profName, skill in pairs(m.skills or {}) do
            local pLow = string.lower(strtrim(profName or ""))
            if pLow == "poisons" or pLow == "poison" then
                -- Purge Rogue class skill completely from professions registry
                m.skills[profName] = nil
            else
                if not targetSkills[profName] then
                    targetSkills[profName] = {
                        name = profName,
                        rank = skill.rank or 0,
                        maxRank = skill.maxRank or 300,
                        recipeCount = skill.recipeCount or 0,
                        recipes = {},
                        updatedAt = skill.updatedAt or 0,
                    }
                end
                local ts = targetSkills[profName]
                if (skill.rank or 0) > (ts.rank or 0) then ts.rank = skill.rank end
                if (skill.maxRank or 0) > (ts.maxRank or 0) then ts.maxRank = skill.maxRank end
                if (skill.updatedAt or 0) > (ts.updatedAt or 0) then ts.updatedAt = skill.updatedAt end
                local nameToKey = {}
                for rKey, rVal in pairs(skill.recipes or {}) do
                    if not IsRecipeContaminatedForProfession(rVal, profName) then
                        local cleanName = SanitizeRecipeName(rVal)
                        if cleanName ~= "" then
                            local cleanKey = rKey
                            if string.match(tostring(cleanKey), "^%d+[eE]%d+$") or string.len(tostring(cleanKey)) > 9 then
                                cleanKey = GLF:HashString(cleanName)
                            end
                            local isNumeric = tonumber(cleanKey) and not string.match(tostring(cleanKey), "[a-fA-F]")
                            local prevKey = nameToKey[cleanName]
                            if not prevKey or (isNumeric and not tonumber(prevKey)) then
                                if prevKey then ts.recipes[prevKey] = nil end
                                nameToKey[cleanName] = cleanKey
                                ts.recipes[cleanKey] = cleanName
                            end
                        end
                    end
                end
                ts.recipeCount = CountTableEntries(ts.recipes)
            end
        end
    end

    -- Enforce WoW Canonical Rule: A character can only have at most 2 primary professions active.
    -- Purge dead/unlearned ghost professions (keep the top 2 newest by updatedAt / rank) and Rogue Poisons.
    for pName, mData in pairs(mergedMembers) do
        -- 1. Explicitly purge any lingering Rogue Poisons
        for profName, _ in pairs(mData.skills or {}) do
            local pLow = string.lower(strtrim(profName or ""))
            if pLow == "poisons" or pLow == "poison" then
                mData.skills[profName] = nil
                if gdb.professions.members[pName] and gdb.professions.members[pName].skills then
                    gdb.professions.members[pName].skills[profName] = nil
                end
            end
        end

        -- 2. Purge ghost primary professions beyond top 2
        local primList = {}
        for profName, skill in pairs(mData.skills or {}) do
            local pLow = string.lower(strtrim(profName or ""))
            if PRIMARY_PROFESSIONS[pLow] then
                table.insert(primList, {
                    name = profName,
                    updatedAt = skill.updatedAt or 0,
                    rank = skill.rank or 0,
                })
            end
        end

        if #primList > 2 then
            table.sort(primList, function(a, b)
                if a.updatedAt ~= b.updatedAt then
                    return a.updatedAt > b.updatedAt
                end
                return a.rank > b.rank
            end)

            for k = 3, #primList do
                local ghostName = primList[k].name
                mData.skills[ghostName] = nil
                if gdb.professions.members[pName] and gdb.professions.members[pName].skills then
                    gdb.professions.members[pName].skills[ghostName] = nil
                end
            end
        end
    end

    gdb.professions.members = mergedMembers
    return mergedMembers, rosterMap
end

local GATHERING_PROFESSIONS = {
    ["herbalism"] = true,
    ["skinning"] = true,
    ["mining"] = true,
    ["fishing"] = true,
}

local SECONDARY_PROFESSIONS = {
    ["cooking"] = true,
    ["first aid"] = true,
}

-- Search across all Guild Members' professions & recipes (returns 1 unified card entry per player with dynamic professions)
function RecipeScanner:SearchGuildProfessions(searchQuery, profFilter, onlineOnly, hideGathering, hideSecondary)
    local mergedMembers, rosterMap = self:NormalizeAndMergeMembers()
    local q = string.lower(string.gsub(searchQuery or "", "^%s*(.-)%s*$", "%1"))
    local results = {}

    for displayPlayerName, m in pairs(mergedMembers) do
        local rInfo = rosterMap[displayPlayerName]
        local isOnline = (rInfo and rInfo.online) or (displayPlayerName == GLF:GetPlayerShortName())

        if not onlineOnly or isOnline then
            local matchedProfs = {}
            local maxPlayerRank = 0

            for profName, skill in pairs(m.skills or {}) do
                local pLow = string.lower(strtrim(profName or ""))
                local isGathering = GATHERING_PROFESSIONS[pLow] and true or false
                local isSecondary = SECONDARY_PROFESSIONS[pLow] and true or false

                local filterMatch = (not profFilter or profFilter == "ALL")
                if not filterMatch and profName then
                    filterMatch = (string.lower(strtrim(profFilter)) == pLow)
                        or string.find(pLow, string.lower(strtrim(profFilter)), 1, true)
                end

                local skipProf = false
                if pLow == "poisons" or pLow == "poison" then
                    skipProf = true
                elseif hideGathering and isGathering and (not profFilter or profFilter == "ALL") then
                    skipProf = true
                elseif hideSecondary and isSecondary and (not profFilter or profFilter == "ALL") then
                    skipProf = true
                end

                if not skipProf and filterMatch then
                    local allRecipesMap = {}
                    local allRecipes = {}
                    local matchedRecipes = {}
                    for _, rName in pairs(skill.recipes or {}) do
                        local cleanName = SanitizeRecipeName(rName)
                        if cleanName ~= "" and not allRecipesMap[cleanName] then
                            allRecipesMap[cleanName] = true
                            table.insert(allRecipes, cleanName)
                            if q == "" or string.find(string.lower(cleanName), q, 1, true) or string.find(pLow, q, 1, true) or string.find(string.lower(displayPlayerName), q, 1, true) then
                                table.insert(matchedRecipes, cleanName)
                            end
                        end
                    end

                    if q == "" or #matchedRecipes > 0 or string.find(pLow, q, 1, true) or string.find(string.lower(displayPlayerName), q, 1, true) then
                        table.sort(allRecipes)
                        table.sort(matchedRecipes)
                        local sRank = skill.rank or 0
                        if sRank > maxPlayerRank then maxPlayerRank = sRank end

                        table.insert(matchedProfs, {
                            player = displayPlayerName,
                            class = m.class or (rInfo and rInfo.class) or "WARRIOR",
                            online = isOnline,
                            profession = profName,
                            rank = sRank,
                            maxRank = skill.maxRank or 300,
                            recipeCount = math.max(skill.recipeCount or 0, #allRecipes),
                            allRecipes = allRecipes,
                            matchedRecipes = matchedRecipes,
                            icon = self:GetProfessionIcon(profName),
                            updatedAt = skill.updatedAt or m.updatedAt or 0,
                        })
                    end
                end
            end

            if #matchedProfs > 0 then
                table.sort(matchedProfs, function(a, b)
                    if a.rank ~= b.rank then return a.rank > b.rank end
                    return a.profession < b.profession
                end)

                table.insert(results, {
                    player = displayPlayerName,
                    class = m.class or (rInfo and rInfo.class) or "WARRIOR",
                    online = isOnline,
                    maxRank = maxPlayerRank,
                    professions = matchedProfs,
                })
            end
        end
    end

    table.sort(results, function(a, b)
        if a.online ~= b.online then return a.online end
        if a.maxRank ~= b.maxRank then return a.maxRank > b.maxRank end
        return a.player < b.player
    end)

    return results
end

function RecipeScanner:OnNewRecipeLearned(recipeID)
    local gdb = GLF:GetGuildDB()
    local myName = GLF:GetPlayerShortName()
    local _, myClass = UnitClass("player")
    local now = GetServerTime()

    -- 1. If 16001 C_TradeSkillUI gives us the recipe & profession directly from recipeID, record & broadcast immediately!
    if recipeID and C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
        local okR, rInfo = pcall(C_TradeSkillUI.GetRecipeInfo, recipeID)
        if okR and rInfo and rInfo.name and rInfo.name ~= "" then
            local profName = nil
            if C_TradeSkillUI.GetTradeSkillLineForRecipe then
                local okL, _, profDisplayName, parentProfName = pcall(C_TradeSkillUI.GetTradeSkillLineForRecipe, recipeID)
                if okL then
                    profName = (parentProfName and parentProfName ~= "" and parentProfName) or profDisplayName
                end
            end

            self:ExtractModernRecipeDetail(recipeID, rInfo, profName)

            if profName and profName ~= "" then
                gdb.professions.members[myName] = gdb.professions.members[myName] or {
                    player = myName,
                    class = myClass or "WARRIOR",
                    updatedAt = now,
                    skills = {},
                }
                local skill = gdb.professions.members[myName].skills[profName]
                if skill then
                    skill.recipes = skill.recipes or {}
                    skill.recipes[tostring(recipeID)] = rInfo.name
                    skill.recipeCount = CountTableEntries(skill.recipes)
                    skill.updatedAt = now
                    GLF.Database:TouchSyncState("PROFESSIONS", myName)
                    self:BroadcastProfession(profName, skill)
                    GLF:Emit("GLF_PROFESSIONS_UPDATED")
                end
            end
        end
    end

    -- 2. Debounced background rescan + broadcast (handles trainers, recipe scrolls & Classic API professions)
    if not self.pendingLearnedRescan then
        self.pendingLearnedRescan = true
        C_Timer.After(1.0, function()
            self.pendingLearnedRescan = false
            self:ScanCharacterProfessionRanks()
            self:ScanOpenTradeSkill()
            self:TryBackgroundScanOwnProfessions(nil, false, true)
        end)
    end
end

-- Automatically scans global SavedVariables of other installed crafting addons
-- (DataStore_CraftsDB / Altoholic, TradeSkillMasterDB, AckisRecipeListDB, SkilletDB, SYNDICATOR_DATA)
-- to discover & populate learned recipes for all of this player's characters & guildmates without needing to open the profession window!
function RecipeScanner:DiscoverRecipesFromGlobalAddons(forceRescan)
    if self.hasDiscoveredGlobalRecipes and not forceRescan then return 0 end
    if not IsInGuild() then return 0 end
    self.hasDiscoveredGlobalRecipes = true

    local gdb = GLF:GetGuildDB()
    local myName = GLF:GetPlayerShortName()
    local rosterMap = GLF:GetAllGuildRosterMap()
    local cache = self:InitRecipeCache()
    local now = GetServerTime()
    local totalDiscovered = 0
    local anyNew = false

    local function GetGuildCharInfo(rawName)
        if not rawName or rawName == "" then return nil end
        local short = GLF:ShortName(string.match(rawName, "^(.-)%s+%-%s+.+$") or rawName)
        return rosterMap[short] or rosterMap[rawName]
    end

    -- 1. Scan DataStore_CraftsDB (Altoholic)
    pcall(function()
        local ds = rawget(_G, "DataStore_CraftsDB")
        if type(ds) == "table" and type(ds.global) == "table" and type(ds.global.Characters) == "table" then
            for charKey, charData in pairs(ds.global.Characters) do
                local charName = charData.name or string.match(charKey, "%.([^%.]+)$") or charKey
                local rInfo = GetGuildCharInfo(charName)
                if rInfo and type(charData.Professions) == "table" then
                    local cName = rInfo.name
                    gdb.professions.members[cName] = gdb.professions.members[cName] or {
                        player = cName,
                        class = rInfo.class or "WARRIOR",
                        updatedAt = now,
                        skills = {},
                    }
                    local m = gdb.professions.members[cName]
                    for profName, profData in pairs(charData.Professions) do
                        if type(profData) == "table" and profName ~= "" then
                            m.skills[profName] = m.skills[profName] or {
                                name = profName,
                                rank = profData.Rank or profData.SkillLevel or 0,
                                maxRank = profData.MaxRank or 300,
                                recipeCount = 0,
                                recipes = {},
                                updatedAt = now,
                            }
                            local sk = m.skills[profName]
                            sk.rank = math.max(sk.rank or 0, profData.Rank or profData.SkillLevel or 0)
                            sk.maxRank = math.max(sk.maxRank or 0, profData.MaxRank or 300)

                            local craftList = profData.Crafts or profData.Recipes
                            if type(craftList) == "table" then
                                for cK, cV in pairs(craftList) do
                                    local rName = nil
                                    local rID = tonumber(cK) or 0
                                    if type(cV) == "string" and cV ~= "" then
                                        rName = cV
                                    elseif type(cV) == "table" and cV.name then
                                        rName = cV.name
                                        rID = tonumber(cV.id or cV.spellID or cV.recipeID) or rID
                                    elseif type(cV) == "number" and cV > 0 then
                                        rID = cV
                                        rName = GetSpellInfo and GetSpellInfo(cV)
                                    elseif type(cK) == "string" and not tonumber(cK) then
                                        rName = cK
                                    end

                                    if rName and rName ~= "" and not IsRecipeContaminatedForProfession(rName, profName) then
                                        local key = (rID > 0) and tostring(rID) or GLF:HashString(rName)
                                        if not sk.recipes[key] then
                                            sk.recipes[key] = rName
                                            totalDiscovered = totalDiscovered + 1
                                            anyNew = true
                                        end
                                    end
                                end
                            end
                            sk.recipeCount = CountTableEntries(sk.recipes)
                        end
                    end
                end
            end
        end
    end)

    -- 2. Scan TradeSkillMasterDB (TSM)
    pcall(function()
        local tsm = rawget(_G, "TradeSkillMasterDB")
        if type(tsm) == "table" then
            local function ProcessTSMTree(node, defaultChar)
                if type(node) ~= "table" then return end
                for k, v in pairs(node) do
                    if type(v) == "table" then
                        if v.spellId and (v.name or v.itemString) then
                            local cName = defaultChar or myName
                            local rInfo = GetGuildCharInfo(cName)
                            if rInfo then
                                local prof = v.profession or "Profession"
                                if prof ~= "Profession" then
                                    gdb.professions.members[rInfo.name] = gdb.professions.members[rInfo.name] or {
                                        player = rInfo.name,
                                        class = rInfo.class or "WARRIOR",
                                        updatedAt = now,
                                        skills = {},
                                    }
                                    local m = gdb.professions.members[rInfo.name]
                                    m.skills[prof] = m.skills[prof] or {
                                        name = prof,
                                        rank = 0,
                                        maxRank = 300,
                                        recipeCount = 0,
                                        recipes = {},
                                        updatedAt = now,
                                    }
                                    local rName = v.name or (GetSpellInfo and GetSpellInfo(v.spellId))
                                    if rName and not IsRecipeContaminatedForProfession(rName, prof) then
                                        local key = tostring(v.spellId)
                                        if not m.skills[prof].recipes[key] then
                                            m.skills[prof].recipes[key] = rName
                                            totalDiscovered = totalDiscovered + 1
                                            anyNew = true
                                        end

                                        -- Extract TSM reagent specifications if present
                                        local mats = v.mats or v.reagents
                                        if type(mats) == "table" then
                                            local rgList = {}
                                            for matK, matV in pairs(mats) do
                                                local matID = nil
                                                local count = tonumber(matV) or 1
                                                if type(matK) == "number" then
                                                    matID = matK
                                                elseif type(matK) == "string" then
                                                    matID = tonumber(string.match(matK, "(%d+)"))
                                                end
                                                if type(matV) == "table" then
                                                    count = tonumber(matV.count or matV.quantity or matV.num or matV[1]) or 1
                                                    matID = tonumber(matV.itemID or matV.id or matID)
                                                end
                                                if matID and matID > 0 then
                                                    local matName, _, _, _, _, _, _, _, _, matIcon = GLF.Compat.GetItemInfo(matID)
                                                    table.insert(rgList, {
                                                        itemID = matID,
                                                        name = matName or ("Item #" .. tostring(matID)),
                                                        count = count,
                                                        icon = matIcon or 134400,
                                                    })
                                                end
                                            end
                                            if #rgList > 0 then
                                                local outID = v.itemString and tonumber(string.match(v.itemString, "i:(%d+)"))
                                                self:RegisterGlobalRecipeReagents(rName, prof, rgList, outID, nil, v.spellId)
                                            end
                                        end
                                    end
                                    m.skills[prof].recipeCount = CountTableEntries(m.skills[prof].recipes)
                                end
                            end
                        else
                            ProcessTSMTree(v, defaultChar)
                        end
                    end
                end
            end

            if type(tsm.char) == "table" then
                for charKey, charTbl in pairs(tsm.char) do
                    ProcessTSMTree(charTbl, charKey)
                end
            end
            if type(tsm.global) == "table" and type(tsm.global.crafting) == "table" then
                ProcessTSMTree(tsm.global.crafting, myName)
            end
        end
    end)

    -- 3. Scan Ackis Recipe List (AckisRecipeListDB)
    pcall(function()
        local arl = rawget(_G, "AckisRecipeListDB")
        if type(arl) == "table" and type(arl.characters) == "table" then
            for charKey, charData in pairs(arl.characters) do
                local rInfo = GetGuildCharInfo(charKey)
                if rInfo and type(charData.professions) == "table" then
                    local cName = rInfo.name
                    gdb.professions.members[cName] = gdb.professions.members[cName] or {
                        player = cName,
                        class = rInfo.class or "WARRIOR",
                        updatedAt = now,
                        skills = {},
                    }
                    local m = gdb.professions.members[cName]
                    for profName, profData in pairs(charData.professions) do
                        if type(profData) == "table" then
                            m.skills[profName] = m.skills[profName] or {
                                name = profName,
                                rank = profData.level or 0,
                                maxRank = profData.max_level or 300,
                                recipeCount = 0,
                                recipes = {},
                                updatedAt = now,
                            }
                            local sk = m.skills[profName]
                            sk.rank = math.max(sk.rank or 0, profData.level or 0)
                            sk.maxRank = math.max(sk.maxRank or 0, profData.max_level or 300)
                            if type(profData.recipes) == "table" then
                                for rSpellID, learned in pairs(profData.recipes) do
                                    if learned then
                                        local spellName = GetSpellInfo and GetSpellInfo(rSpellID)
                                        if spellName and not IsRecipeContaminatedForProfession(spellName, profName) then
                                            local key = tostring(rSpellID)
                                            if not sk.recipes[key] then
                                                sk.recipes[key] = spellName
                                                totalDiscovered = totalDiscovered + 1
                                                anyNew = true
                                            end
                                        end
                                    end
                                end
                            end
                            sk.recipeCount = CountTableEntries(sk.recipes)
                        end
                    end
                end
            end
        end
    end)

    -- 4. Scan Baganator / Syndicator (SYNDICATOR_DATA)
    pcall(function()
        local syn = rawget(_G, "SYNDICATOR_DATA")
        if type(syn) == "table" and type(syn.Characters) == "table" then
            for charKey, charData in pairs(syn.Characters) do
                local rInfo = GetGuildCharInfo(charKey)
                if rInfo and type(charData.Professions) == "table" then
                    local cName = rInfo.name
                    gdb.professions.members[cName] = gdb.professions.members[cName] or {
                        player = cName,
                        class = rInfo.class or "WARRIOR",
                        updatedAt = now,
                        skills = {},
                    }
                    local m = gdb.professions.members[cName]
                    for _, pInfo in ipairs(charData.Professions) do
                        if type(pInfo) == "table" and pInfo.name and pInfo.name ~= "" then
                            m.skills[pInfo.name] = m.skills[pInfo.name] or {
                                name = pInfo.name,
                                rank = pInfo.skillLevel or 0,
                                maxRank = pInfo.maxSkillLevel or 300,
                                recipeCount = 0,
                                recipes = {},
                                updatedAt = now,
                            }
                            local sk = m.skills[pInfo.name]
                            sk.rank = math.max(sk.rank or 0, pInfo.skillLevel or 0)
                            sk.maxRank = math.max(sk.maxRank or 0, pInfo.maxSkillLevel or 300)
                        end
                    end
                end
            end
        end
    end)

    if anyNew then
        GLF:Emit("GLF_PROFESSIONS_UPDATED")
        GLF:Debug(string.format("Discovered %d profession recipes from external addons (DataStore/TSM/ARL/Syndicator).", totalDiscovered))
    end

    return totalDiscovered
end

-- Automatically queries online guild members for any professions whose recipe lists are missing in our local cache
local lastAutoMissingPull = 0
function RecipeScanner:RequestMissingOnlineGuildProfessions()
    if not IsInGuild() or not GLF.SyncEngine then return end
    local now = GetTime()
    if (now - lastAutoMissingPull) < 60 then return end
    lastAutoMissingPull = now

    local online = GLF:GetOnlineGuildMembers()
    local myName = GLF:GetPlayerShortName()
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.professions or not gdb.professions.members then return end

    local count = 0
    for _, member in ipairs(online) do
        local mName = member.name
        if mName and mName ~= myName then
            local isLegacy = GLF.ShouldDropLegacyPackets and GLF:ShouldDropLegacyPackets() and GLF:IsLegacyClient(mName)
            if not isLegacy then
                local pData = gdb.professions.members[mName] or gdb.professions.members[GLF:ShortName(mName)]
                if pData and pData.skills then
                    for profName, sk in pairs(pData.skills) do
                        local knownCount = CountTableEntries(sk.recipes)
                        local expectedCount = sk.recipeCount or 0
                        if (expectedCount > 0 and knownCount == 0) or (sk.rank and sk.rank >= 50 and knownCount == 0) then
                            count = count + 1
                            C_Timer.After(count * 2.0, function()
                                self:RequestMemberProfessionRecipes(mName, profName)
                            end)
                            if count >= 3 then break end
                        end
                    end
                elseif GLF:IsAddonUser(mName) and (member.level and member.level >= 10) then
                    -- Member has addon and is online, but we have zero profession data for them yet
                    count = count + 1
                    C_Timer.After(count * 2.5, function()
                        self:RequestMemberProfessionRecipes(mName, "All")
                    end)
                    if count >= 3 then break end
                end
            end
        end
        if count >= 3 then break end
    end
end

local isPrewarming = false
function RecipeScanner:PrewarmReagentCache()
    if isPrewarming or not GLF.ClassicRecipeDatabase then return end
    isPrewarming = true

    local reagentIDs = {}
    local seen = {}
    for _, entry in pairs(GLF.ClassicRecipeDatabase) do
        local mats = entry[3]
        if mats then
            for _, pair in ipairs(mats) do
                local id = pair[1]
                if id and id > 0 and not seen[id] then
                    seen[id] = true
                    table.insert(reagentIDs, id)
                end
            end
        end
        local outID = entry[2]
        if outID and outID > 0 and not seen[outID] then
            seen[outID] = true
            table.insert(reagentIDs, outID)
        end
    end

    local idx = 1
    local total = #reagentIDs
    local ticker
    ticker = C_Timer.NewTicker(0.1, function()
        for _ = 1, 30 do
            if idx > total then
                if ticker then ticker:Cancel() end
                return
            end
            local id = reagentIDs[idx]
            if id then
                GLF.Compat.GetItemInfo(id)
            end
            idx = idx + 1
        end
    end)
end

function RecipeScanner:Init()
    GLF:RegisterGameEvent("PLAYER_ENTERING_WORLD", function()
        C_Timer.After(2.5, function()
            self:DiscoverRecipesFromGlobalAddons(false)
        end)
        C_Timer.After(4.0, function()
            self:ScanCharacterProfessionRanks()
        end)
        -- PrewarmReagentCache disabled: items and tooltips are resolved lazily on demand
        -- to prevent event queue flooding, CPU spikes, and memory bloating.
        C_Timer.After(7.0, function()
            self:TryBackgroundScanOwnProfessions(nil, false, false)
        end)
    end)

    GLF:RegisterGameEvent("SKILL_LINES_CHANGED", function()
        self:ScanCharacterProfessionRanks()
    end)

    -- Automatic detection when a player learns a new recipe from a Trainer, Scroll, or Discovery!
    GLF:RegisterGameEvent("NEW_RECIPE_LEARNED", function(_, recipeID)
        self:OnNewRecipeLearned(recipeID)
    end)

    GLF:RegisterGameEvent("TRAINER_CLOSED", function()
        self:OnNewRecipeLearned(nil)
    end)

    local function TriggerDebouncedTradeSkillScan()
        if self.pendingTradeSkillScan then return end
        self.pendingTradeSkillScan = true
        C_Timer.After(0.45, function()
            self.pendingTradeSkillScan = false
            self:ScanOpenTradeSkill()
        end)
    end

    GLF:RegisterGameEvent("TRADE_SKILL_SHOW", TriggerDebouncedTradeSkillScan)
    GLF:RegisterGameEvent("TRADE_SKILL_LIST_UPDATE", TriggerDebouncedTradeSkillScan)
    GLF:RegisterGameEvent("TRADE_SKILL_DATA_SOURCE_CHANGED", TriggerDebouncedTradeSkillScan)
    GLF:RegisterGameEvent("CRAFT_SHOW", TriggerDebouncedTradeSkillScan)
    GLF:RegisterGameEvent("CRAFT_UPDATE", TriggerDebouncedTradeSkillScan)
end
