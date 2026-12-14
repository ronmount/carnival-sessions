package.path = "carnival_sessions/scripts/vscripts/?.lua;" .. package.path

DOTA_MAX_PLAYERS = 3
DOTA_TEAM_GOODGUYS = 2
DOTA_TEAM_SPECTATOR = 1
DOTA_CONNECTION_STATE_CONNECTED = 2
DOTA_GAMERULES_STATE_HERO_SELECTION = 2
DOTA_GAMERULES_STATE_GAME_IN_PROGRESS = 5
DOTA_GAMERULES_STATE_POST_GAME = 7
DOTA_ModifyGold_Unspecified = 0
DOTA_ITEM_MAX = 24

local bombastic = "item_dark_carnival_relic_bombastic_ordnance"
local trample = "item_dark_carnival_relic_trample_hooves"
local state = DOTA_GAMERULES_STATE_HERO_SELECTION
local time = 0
local events, feedback, thinks, netTables, hud = {}, {}, {}, {}, {}
local gold = { [0] = 0, [1] = 0, [2] = 0 }
local players = {}
local heroes = {}
for id = 0, 2 do
    local ability = { EndCooldown = function(self) self.ready = true end }
    local item = { EndCooldown = function(self) self.ready = true end }
    players[id] = { GetPlayerID = function() return id end }
    heroes[id] = {
        level = 1, health = 10, mana = 5, grants = {}, ability = ability, item = item,
        IsAlive = function(self) return self.health > 0 end,
        IsRealHero = function() return true end,
        IsNull = function() return false end,
        GetLevel = function(self) return self.level end,
        HeroLevelUp = function(self) self.level = self.level + 1 end,
        AddItemByName = function(self, name)
            self.grants[name] = (self.grants[name] or 0) + 1
            return { IsNull = function() return false end }
        end,
        GetAbilityCount = function() return 1 end,
        GetAbilityByIndex = function(_, slot) if slot == 0 then return ability end end,
        GetItemInSlot = function(_, slot) if slot == 0 then return item end end,
        FindAllModifiers = function() return {} end,
        HasModifier = function() return false end,
        SetHealth = function(self, amount) self.health = amount end,
        SetMana = function(self, amount) self.mana = amount end,
        GetMaxHealth = function() return 100 end,
        GetMaxMana = function() return 50 end,
    }
end

function GetMapName() return "camp" end
function Time() return time end
function EntIndexToHScript(index) return players[index - 10] end
function LoadKeyValues(path)
    assert(path == "scripts/npc/npc_items_relics.txt")
    return {
        [trample] = { ItemIsNeutralPassiveDrop = "1" },
        [bombastic] = { ItemIsNeutralPassiveDrop = "1" },
        item_unrelated = { ItemIsNeutralPassiveDrop = "1" },
        item_dark_carnival_relic_satchel = {},
    }
end

GameRules = {
    State_Get = function() return state end,
    GetGameTime = function() return time end,
    PlayerHasCustomGameHostPrivileges = function() return false end,
}
PlayerResource = {
    IsValidPlayerID = function(_, id) return players[id] ~= nil end,
    GetTeam = function(_, id) return id == 2 and DOTA_TEAM_SPECTATOR or DOTA_TEAM_GOODGUYS end,
    IsFakeClient = function() return false end,
    GetPlayer = function(_, id) return players[id] end,
    GetPlayerCount = function() return 2 end,
    GetSteamAccountID = function(_, id) return 100 + id end,
    GetConnectionState = function() return DOTA_CONNECTION_STATE_CONNECTED end,
    GetSelectedHeroEntity = function(_, id) return heroes[id] end,
    ModifyGold = function(_, id, amount) gold[id] = gold[id] + amount end,
    GetGold = function(_, id) return gold[id] end,
}
CustomUI = {
    DynamicHud_Create = function(_, id, name, layout)
        assert(name == "carnival_sessions_gym")
        assert(layout == "file://{resources}/layout/custom_game/carnival_sessions_gym.xml")
        hud[id] = (hud[id] or 0) + 1
    end,
}
CustomGameEventManager = {
    RegisterListener = function(_, name, callback) events[name] = callback end,
    Send_ServerToPlayer = function(_, player, name, result)
        assert(name == "carnival_sessions_gym_feedback")
        feedback[player:GetPlayerID()] = result
    end,
}
CustomNetTables = {
    SetTableValue = function(_, name, key, values)
        assert(name == "carnival_session")
        netTables[key] = values
    end,
}

local gym = require("carnival_gym")
local restarted = 0
gym.start({ SetContextThink = function(_, name, callback) thinks[name] = callback end }, {
    gold = 1000, level = 3, item = "", hostAccount = 100,
    restart = function() restarted = restarted + 1 end,
})

local tick = thinks.carnival_sessions_gym_start
local act = events.carnival_sessions_gym_action
local reset = events.carnival_sessions_gym_reset
local function send(source, event)
    time = time + 1
    act(source, event)
end

send(10, { action = "gold", amount = 1000 })
assert(gold[0] == 0, "The panel actions must wait for the fight to start")
state = DOTA_GAMERULES_STATE_GAME_IN_PROGRESS
tick()
tick()
assert(hud[0] == 1 and hud[1] == 1 and hud[2] == nil)
assert(netTables.gym_host["0"] == 1 and netTables.gym_host["1"] == nil)
assert(netTables.gym_souvenirs.chunks == 1)
local published = {}
for _, souvenir in pairs(netTables.gym_souvenirs_1) do published[souvenir] = true end
assert(published[bombastic] and published[trample] and not published.item_unrelated)

send(11, { action = "gold", amount = 1000, PlayerID = 0 })
assert(gold[0] == 1000 and gold[1] == 2000, "Client-supplied player IDs do not change the target")
send(11, { action = "gold", amount = 100000 })
send(12, { action = "gold", amount = 1000 })
assert(gold[1] == 2000 and gold[2] == 0)
send(11, { action = "levels", amount = 5 })
assert(heroes[0].level == 3 and heroes[1].level == 8)
heroes[1].level = 29
send(11, { action = "levels", amount = 5 })
assert(heroes[1].level == 30)

send(11, { action = "souvenir", souvenir = "item_blink" })
assert(heroes[1].grants.item_blink == nil)
send(11, { action = "souvenir", souvenir = bombastic })
assert(heroes[1].grants[bombastic] == 1 and heroes[0].grants[bombastic] == nil)
assert(feedback[1].status == "ok")
send(11, { action = "souvenir", souvenir = bombastic })
assert(heroes[1].grants[bombastic] == 1 and feedback[1].status == "already_granted")

heroes[1].health, heroes[1].mana = 7, 4
send(11, { action = "restore" })
assert(heroes[1].health == 100 and heroes[1].mana == 50 and heroes[1].ability.ready and heroes[1].item.ready)
reset(11)
assert(restarted == 0)
reset(10)
reset(10)
assert(restarted == 1)

print("Gym panel passed: catalogue, participant actions, restore, duplicate protection, and host-only restart.")
