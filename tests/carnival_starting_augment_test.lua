-- Run from the project root: lua tests/carnival_starting_augment_test.lua
package.path = "carnival_sessions/scripts/vscripts/?.lua;" .. package.path

local catalog = require("carnival_blessings")
local augment = require("carnival_starting_augment")
local hero, otherHero = {}, {}
local items = {}
local nextEntity = 0

local function definition(ability, values)
    return { BaseClass = "item_dark_carnival_affix", AbilityValues = { [ability] = { damage = values } } }
end

function LoadKeyValues(path)
    assert(path == "scripts/npc/npc_items_affixes.txt")
    local data = {
        eligible = definition("known_ability", "5 10 15 20"),
        later = definition("known_ability", "0 0 1 2"),
        other = definition("other_ability", "5 10 15 20"),
        special = definition("known_ability", "5 10 15 20"),
        disabled = definition("known_ability", "5 10 15 20"),
    }
    data.special.AffixPool = "Shard"
    data.disabled.AffixDropDisabled = "1"
    return { DOTAAbilities = data }
end

function hero:FindAbilityByName(name) return name == "known_ability" and true or nil end
function hero:GetPlayerOwnerID() return 0 end
function hero:AddItem(item) items[#items + 1] = item end

Entities = {
    FindAllByClassname = function(_, class)
        assert(class == "item_dark_carnival_affix")
        return items
    end,
}

function RandomInt(first, last)
    assert(first == 1 and last == 1)
    return first
end

function CreateItem(name, owner, purchaser)
    nextEntity = nextEntity + 1
    local entity = nextEntity
    return {
        level = 1,
        entindex = function() return entity end,
        GetAbilityName = function() return name end,
        GetOwnerEntity = function() return owner end,
        GetPurchaser = function() return purchaser end,
        GetItemSlot = function() return -1 end,
        SetLevel = function(self, level) self.level = level end,
        GetLevel = function(self) return self.level end,
    }
end

function UTIL_Remove(item)
    for index, current in ipairs(items) do
        if current == item then
            table.remove(items, index)
            return
        end
    end
    error("Tried to remove an unknown item")
end

local power = catalog.tracks[1]
local pool = augment.loadPool()
local function totalsAtRank(rank)
    local nodes = {}
    for index = 1, rank do nodes[index] = power.nodes[index].id end
    return assert(catalog.validateSelection(nodes)).totals
end

for rank, level in pairs({ [3] = 0, [4] = 1, [6] = 2, [8] = 3 }) do
    items = {}
    augment.apply(pool, hero, augment.snapshot(), totalsAtRank(rank))
    if level == 0 then
        assert(#items == 0)
    else
        assert(#items == 1 and items[1]:GetAbilityName() == "eligible" and items[1]:GetLevel() == level)
    end
end

local earlier = CreateItem("eligible", hero, hero)
items = { earlier }
local snapshot = augment.snapshot()
local teammate = CreateItem("eligible", otherHero, nil)
local profile = CreateItem("eligible", hero, nil)
items = { earlier, teammate, profile }
augment.apply(pool, hero, snapshot, totalsAtRank(8))
assert(#items == 3 and earlier:GetLevel() == 1 and teammate:GetLevel() == 1 and profile:GetLevel() == 3)
augment.apply(pool, hero, snapshot, totalsAtRank(0))
assert(#items == 2 and items[1] == earlier and items[2] == teammate)

print("Starting augment passed: ranks 3/4/6/8, hero pool, and profile replacement/reset.")
