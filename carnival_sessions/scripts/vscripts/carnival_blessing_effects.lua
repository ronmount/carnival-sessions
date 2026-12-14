local startingAugment = require("carnival_starting_augment")
local effects = {}
local modifierName = "modifier_dark_carnival_game_mode_modifier"
local startingGoldId = 33
local startingLifeId = 47

local function hasKnownOwner(modifier, hero)
    local caster = modifier:GetCaster()
    return modifier:GetAbility() == nil and (caster == nil or caster == hero)
end

function effects.start(gameMode, getSelection, practiceGold)
    local started = {}
    local augmentPool = startingAugment.loadPool()
    ListenToGameEvent("npc_spawned", function(event)
        local hero = EntIndexToHScript(event.entindex)
        if not hero or not hero:IsRealHero() then
            return
        end
        local playerId = hero:GetPlayerOwnerID()
        if started[playerId] or not PlayerResource:IsValidPlayerID(playerId) then
            return
        end
        local selection = getSelection(playerId)
        if not selection then
            return
        end
        started[playerId] = true

        -- The native rules add the profile's modifier batch after this spawn callback.
        local preexisting = {}
        local preexistingAugments = startingAugment.snapshot()
        for _, modifier in ipairs(hero:FindAllModifiersByName(modifierName)) do
            preexisting[modifier:GetSerialNumber()] = true
        end
        local spawned = GameRules:GetGameTime()
        gameMode:SetContextThink("carnival_sessions_apply_blessings_" .. playerId, function()
            if hero:IsNull() or PlayerResource:GetSelectedHeroEntity(playerId) ~= hero then
                started[playerId] = nil
                return
            end
            local beforeSpeed = hero:GetDisplayAttackSpeed()
            local beforeStrength = hero:GetStrength()
            local beforeGold = hero:GetGold()

            local removed = 0
            for _, modifier in ipairs(hero:FindAllModifiersByName(modifierName)) do
                if not preexisting[modifier:GetSerialNumber()] and hasKnownOwner(modifier, hero)
                    and modifier:GetDuration() < 0 and math.abs(modifier:GetCreationTime() - spawned) < 0.1 then
                    modifier:Destroy()
                    removed = removed + 1
                end
            end
            local applied = 0
            for id, value in pairs(selection.totals) do
                if id ~= startingGoldId and id ~= startingLifeId and not startingAugment.handles(id)
                    and hero:AddNewModifier(hero, nil, modifierName, { game_mode_modifier_id = id, value_scale = value }) then
                    applied = applied + 1
                end
            end
            -- The native mode snapshots starting gold before add-on modifiers can affect it.
            local startingGold = (selection.totals[startingGoldId] or 0) + (practiceGold or 0)
            if beforeGold ~= startingGold then
                PlayerResource:SetGold(playerId, 0, false)
                PlayerResource:SetGold(playerId, startingGold, true)
            end
            -- The stock pickup updates the mode's life counter and honors its current maximum.
            if selection.totals[startingLifeId] then
                local heart = CreateItem("item_dark_carnival_life_pickup", hero, hero)
                if heart then
                    hero:AddItem(heart)
                end
            end
            startingAugment.apply(augmentPool, hero, preexistingAugments, selection.totals)
            hero:CalculateStatBonus(true)
            gameMode:SetContextThink("carnival_sessions_measure_blessings_" .. playerId, function()
                print("[Carnival Sessions] Player " .. playerId .. " spent " .. selection.cost .. " points"
                    .. ", cleared " .. removed .. " spawn modifiers, added " .. applied
                    .. ", attack speed " .. beforeSpeed .. " -> " .. hero:GetDisplayAttackSpeed()
                    .. ", strength " .. beforeStrength .. " -> " .. hero:GetStrength()
                    .. ", gold " .. beforeGold .. " -> " .. hero:GetGold())
            end, 0.1)
        end, 0.1)
    end, nil)
end

return effects
