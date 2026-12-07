-- Run in an isolated camp addon after committing rank 6 of Spells on Dark Seer.
-- The test copy passes the actual modifier handle created by the normal effect pipeline.
local probe = {}
local directions = { Vector(1, 0, 0), Vector(0, 1, 0), Vector(-1, 0, 0) }
local dummyHealth = 1000

local function cast(gameMode, hero, ability, label, distances, expected, afterCast)
    local casterOrigin = hero:GetAbsOrigin()
    local isShell = ability:GetAbilityName() == "dark_seer_ion_shell"
    local center = isShell and casterOrigin or casterOrigin + Vector(80, 0, 0)
    local targets = {}
    for index, distance in ipairs(distances) do
        local position = GetGroundPosition(center + directions[index] * distance, hero)
        local target = CreateUnitByName("npc_dota_creep_badguys_melee", position, false, nil, nil, DOTA_TEAM_BADGUYS)
        assert(target, "Could not create an audit target")
        target:SetAbsOrigin(position)
        target:SetBaseMaxHealth(dummyHealth)
        target:SetMaxHealth(dummyHealth)
        target:SetHealth(dummyHealth)
        target:AddNewModifier(target, nil, "modifier_stunned", { duration = 3 })
        targets[index] = { unit = target, distance = (target:GetAbsOrigin() - center):Length2D() }
    end

    print(string.format("[Carnival AoE] %s: ability radius %d, targeting radius %d",
        label, ability:GetSpecialValueFor("radius"), ability:GetAOERadius()))
    ability:EndCooldown()
    hero:SetMana(hero:GetMaxMana())
    if isShell then
        hero:CastAbilityOnTarget(hero, ability, hero:GetPlayerOwnerID())
    else
        hero:CastAbilityOnPosition(center, ability, hero:GetPlayerOwnerID())
    end
    gameMode:SetContextThink("carnival_aoe_measure_" .. label, function()
        local matches = true
        for index, info in ipairs(targets) do
            local damage = dummyHealth - info.unit:GetHealth()
            print(string.format("[Carnival AoE] %s: distance %.1f, damage %d", label, info.distance, damage))
            matches = matches and (damage > 0) == expected[index]
            UTIL_Remove(info.unit)
        end
        if isShell then hero:RemoveModifierByName("modifier_dark_seer_ion_shell") end
        if afterCast then
            gameMode:SetContextThink("carnival_aoe_next_cast", function() afterCast(matches) end, 0.25)
        end
    end, 1.15)
end

function probe.run(gameMode, hero, modifier)
    assert(hero:GetUnitName() == "npc_dota_hero_dark_seer", "Choose Dark Seer for the Vacuum audit")
    local vacuum = assert(hero:FindAbilityByName("dark_seer_vacuum_dc"), "Stock Carnival Vacuum is missing")
    local shell = assert(hero:FindAbilityByName("dark_seer_ion_shell"), "Stock Ion Shell is missing")
    local vacuumDistances = { 350, 425, 475 }
    local shellDistances = { 240, 300, 350 }
    local withBonus = { true, true, false }
    local withoutBonus = { true, false, false }
    vacuum:SetLevel(1)
    shell:SetLevel(1)
    gameMode:SetContextThink("carnival_aoe_cast_upgraded", function()
        cast(gameMode, hero, vacuum, "vacuum-upgraded", vacuumDistances, withBonus, function(vacuumUpgraded)
            cast(gameMode, hero, shell, "shell-upgraded", shellDistances, withBonus, function(shellUpgraded)
                modifier:Destroy()
                cast(gameMode, hero, vacuum, "vacuum-baseline", vacuumDistances, withoutBonus, function(vacuumBaseline)
                    print("[Carnival AoE] " .. (vacuumUpgraded and vacuumBaseline and "PASS" or "FAIL") .. " actual Vacuum damage boundary")
                    cast(gameMode, hero, shell, "shell-baseline", shellDistances, withoutBonus, function(shellBaseline)
                        print("[Carnival AoE] " .. (shellUpgraded and shellBaseline and "PASS" or "FAIL") .. " actual Ion Shell damage boundary")
                    end)
                end)
            end)
        end)
    end, 1.5)
end

return probe
