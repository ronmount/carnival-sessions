local startingAugment = {}
local affixClass = "item_dark_carnival_affix"
local startId = 32
local upgradeId = 39

local function hasCommonEffect(values)
    for _, value in pairs(values) do
        if type(value) == "table" then
            value = value.value
        end
        local first = type(value) == "string" and value:match("^%s*(%S+)") or value
        if tonumber(first) and tonumber(first) ~= 0 then
            return true
        end
    end
    return false
end

local function hasHeroAbility(definition, hero)
    for abilityName, values in pairs(definition.AbilityValues or {}) do
        if type(values) == "table" and hero:FindAbilityByName(abilityName) and hasCommonEffect(values) then
            return true
        end
    end
    return false
end

function startingAugment.loadPool()
    local definitions = LoadKeyValues("scripts/npc/npc_items_affixes.txt") or {}
    local pool = {}
    for name, definition in pairs(definitions.DOTAAbilities or definitions) do
        if type(definition) == "table" and definition.BaseClass == affixClass
            and (not definition.AffixPool or definition.AffixPool == "")
            and tonumber(definition.AffixDropDisabled) ~= 1 then
            pool[name] = definition
        end
    end
    if next(pool) == nil then
        print("[Carnival Sessions] Starting augments unavailable: could not load stock affix definitions")
    end
    return pool
end

function startingAugment.snapshot()
    local seen = {}
    for _, item in ipairs(Entities:FindAllByClassname(affixClass)) do
        seen[item:entindex()] = true
    end
    return seen
end

function startingAugment.handles(id)
    return id == startId or id == upgradeId
end

function startingAugment.apply(pool, hero, beforeSpawn, totals)
    local level = totals[startId] and (1 + (totals[upgradeId] or 0))
    -- Reuse the profile's starting item, if the native mode already granted one at spawn.
    for _, item in ipairs(Entities:FindAllByClassname(affixClass)) do
        local name = item:GetAbilityName()
        if not beforeSpawn[item:entindex()] and (item:GetOwnerEntity() == hero or item:GetPurchaser() == hero)
            and pool[name] and hasHeroAbility(pool[name], hero) then
            local slot = item:GetItemSlot()
            local inInventory = slot >= 0 and hero:GetItemInSlot(slot) == item
            if level then
                item:SetLevel(level)
                -- Re-add early grants once the native affix manager can move them into its stash.
                if inInventory then
                    local taken = hero:TakeItem(item)
                    if taken then
                        hero:AddItem(taken)
                    end
                end
                print("[Carnival Sessions] Starting augment for player " .. hero:GetPlayerOwnerID()
                    .. " set to level " .. item:GetLevel() .. " (" .. name .. ")")
            else
                if inInventory then
                    hero:RemoveItem(item)
                else
                    UTIL_Remove(item)
                end
                print("[Carnival Sessions] Cleared profile starting augment for player " .. hero:GetPlayerOwnerID())
            end
            return
        end
    end

    if not level then
        return
    end
    local candidates = {}
    for name, definition in pairs(pool) do
        if hasHeroAbility(definition, hero) then
            candidates[#candidates + 1] = name
        end
    end
    local name = #candidates > 0 and candidates[RandomInt(1, #candidates)]
    local item = name and CreateItem(name, hero, hero)
    if not item then
        print("[Carnival Sessions] No valid starting augment for " .. hero:GetUnitName())
        return
    end
    item:SetLevel(level)
    hero:AddItem(item)
    print("[Carnival Sessions] Granted starting augment to player " .. hero:GetPlayerOwnerID()
        .. " at level " .. item:GetLevel() .. " (" .. name .. ")")
end

return startingAugment
