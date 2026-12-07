-- Copy this file into scripts/vscripts of an isolated test addon and call start(gameMode) on camp.
local probe = {}
local catalog = require("carnival_blessings")
local modifierName = "modifier_dark_carnival_game_mode_modifier"

local function attackDamage(hero)
    return hero:GetAverageTrueAttackDamage(hero)
end

local function moveSpeed(hero)
    return hero:GetMoveSpeedModifier(hero:GetBaseMoveSpeed(), false)
end

local function magicResistance(hero, attacker)
    local health = hero:GetHealth()
    hero:SetHealth(hero:GetMaxHealth())
    local damage = ApplyDamage({ victim = hero, attacker = attacker, damage = 200, damage_type = DAMAGE_TYPE_MAGICAL })
    hero:SetHealth(health)
    return 1 - damage / 200
end

local measurements = {
    [44] = { function(hero) return hero:GetPhysicalArmorValue(false) end, 1 },
    [46] = { magicResistance, 0.01 },
    [48] = { moveSpeed, 0.01, true },
    [49] = { function(hero) return hero:GetDisplayAttackSpeed() end, 1 },
    [50] = { function(hero) return hero:GetDisplayAttackSpeed() end, 0.01, true },
    [51] = { function(hero) return hero:GetSpellAmplification(false) end, 0.01 },
    [55] = { function(hero) return hero:GetMaxHealth() end, 1, false, true },
    [58] = { function(hero) return hero:GetMaxMana() end, 1, false, true },
    [61] = { moveSpeed, 1 },
    [64] = { function(hero) return hero:GetAgility() end, 1 },
    [66] = { function(hero) return hero:Script_GetAttackRange() end, 1 },
    [68] = { function(hero) return hero:FindAbilityByName("hoodwink_bushwhack"):GetAOERadius() end, 1 },
    [70] = { function(hero) return hero:GetCastRangeBonus() end, 1 },
    [74] = { function(hero) return hero:GetCooldownReduction() end, -0.01 },
    [80] = { function(hero) return hero:GetStrength() end, 1 },
    [83] = { attackDamage, 1 },
    [84] = { function(hero) return hero:GetEvasion() end, 0.01 },
}

local oneShot = { [32] = true, [33] = true, [39] = true }

local function summarize(node, track, status, detail)
    print(string.format("[Blessing Audit] %s | %d | %s | %d | %s | %s",
        track.key, node.id, node.key, node.modifierId, status, detail))
end

local function measure(hero, target, id)
    if id == 60 then
        hero:SetHealth(50)
        hero:AddItem(CreateItem("item_dark_carnival_health_potion", hero, hero))
    elseif id == 71 or id == 72 then
        hero:SetHealth(50)
        if id == 71 then
            hero:PerformAttack(target, false, true, true, true, false, false, true)
        else
            ApplyDamage({ victim = target, attacker = hero, damage = 200,
                damage_type = DAMAGE_TYPE_MAGICAL, ability = hero:FindAbilityByName("hoodwink_bushwhack") })
        end
    else
        return measurements[id][1](hero, target)
    end
    return hero:GetHealth() - 50
end

local function testNode(hero, target, track, node)
    local id = node.modifierId
    if oneShot[id] then
        summarize(node, track, "SCENARIO", "starting grant; use the actual spawn path")
        return
    end
    local metric = measurements[id]
    local hasProbe = metric or id == 60 or id == 71 or id == 72
    local before = hasProbe and measure(hero, target, id)
    local native = hero:AddNewModifier(hero, nil, modifierName,
        { game_mode_modifier_id = id, value_scale = node.value })
    if not native then
        summarize(node, track, "NO_MODIFIER", "engine returned nil")
        return
    end
    hero:CalculateStatBonus(true)
    local ok, err = pcall(function()
        if not hasProbe then
            summarize(node, track, "SCENARIO", "modifier created; requires a native gameplay action")
            return
        end
        local after = measure(hero, target, id)
        local expected = metric and node.value * metric[2] or 0
        if metric and metric[3] then expected = expected * before end
        if metric and metric[4] then expected = expected * hero:GetLevel() end
        if id == 60 then expected = before * node.value / 100 end
        local delta = after - before
        local tolerance = id == 60 and 1 or 0.001
        local matched = expected ~= 0 and math.abs(delta - expected) < tolerance
        local status = matched and math.abs(delta) > 0.001 and "EXACT"
            or math.abs(delta) > 0.001 and "DELTA" or "NO_DELTA"
        summarize(node, track, status, string.format("%.4f -> %.4f, delta %.4f, predicted %.4f",
            before, after, delta, expected))
    end)
    native:Destroy()
    hero:CalculateStatBonus(true)
    if not ok then error(err) end
end

function probe.start(gameMode)
    local seeded = false
    ListenToGameEvent("npc_spawned", function(event)
        local hero = EntIndexToHScript(event.entindex)
        if seeded or not hero or not hero:IsRealHero() or hero:GetPlayerOwnerID() ~= 0 then return end
        seeded = true
        hero:AddNewModifier(hero, nil, modifierName, { game_mode_modifier_id = 80, value_scale = 20 })
        gameMode:SetContextThink("carnival_blessing_seed_gold", function()
            PlayerResource:SetGold(0, 100, true)
            print("[Blessing Audit] Seeded 100 profile-like starting gold before add-on normalization")
        end, 0.03)
        print("[Blessing Audit] Seeded a profile-like spawn modifier (+20 all stats)")
    end, nil)
    local startedAt
    gameMode:SetContextThink("carnival_blessing_effects_probe", function()
        local hero = PlayerResource:GetSelectedHeroEntity(0)
        if GameRules:State_Get() ~= DOTA_GAMERULES_STATE_GAME_IN_PROGRESS or not hero then return 0.25 end
        startedAt = startedAt or Time()
        if Time() - startedAt < 1 then return 0.25 end
        if hero:GetUnitName() ~= "npc_dota_hero_hoodwink" then
            print("[Blessing Audit] Choose Hoodwink to run this probe")
            return
        end
        for _ = 1, 5 do hero:HeroLevelUp(false) end
        hero:FindAbilityByName("hoodwink_bushwhack"):SetLevel(1)
        local target = CreateUnitByName("npc_dota_creep_badguys_melee", hero:GetAbsOrigin() + Vector(100, 0, 0),
            false, nil, nil, DOTA_TEAM_BADGUYS)
        if target then
            target:SetBaseMaxHealth(100000)
            target:SetMaxHealth(100000)
            target:SetHealth(100000)
        end
        local count = 0
        for _, track in ipairs(catalog.tracks) do
            for _, node in ipairs(track.nodes) do
                local ok, err = pcall(testNode, hero, target, track, node)
                if not ok then summarize(node, track, "ERROR", tostring(err)) end
                count = count + 1
            end
        end
        if target then UTIL_Remove(target) end
        hero:SetHealth(hero:GetMaxHealth())
        print("[Blessing Audit] Complete: " .. count .. " nodes")
    end, 0.25)
end

return probe
