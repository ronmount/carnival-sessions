DOTA_MAX_TEAM_PLAYERS = 24
DOTA_TEAM_SPECTATOR = 1
DOTA_TEAM_GOODGUYS = 2
DOTA_TEAM_NOTEAM = 5
DOTA_CONNECTION_STATE_CONNECTED = 2
DOTA_CONNECTION_STATE_DISCONNECTED = 3
DOTA_CONNECTION_STATE_ABANDONED = 4
DOTA_CONNECTION_STATE_LOADING = 5
DOTA_GAMERULES_STATE_WAIT_FOR_PLAYERS_TO_LOAD = 1
DOTA_GAMERULES_STATE_HERO_SELECTION = 2
DOTA_GAMERULES_STATE_POST_GAME = 7
DOTA_GAMERULES_STATE_CUSTOM_GAME_SETUP = 10

local mapName = "dota"
local state = DOTA_GAMERULES_STATE_CUSTOM_GAME_SETUP
local options = { difficulty = "4" }
local players = {
    [0] = { account = 100, connection = DOTA_CONNECTION_STATE_CONNECTED },
    [7] = { account = 3100000000, connection = DOTA_CONNECTION_STATE_DISCONNECTED, team = DOTA_TEAM_NOTEAM },
    [9] = { account = 102, connection = DOTA_CONNECTION_STATE_ABANDONED },
    [10] = { account = 103, team = DOTA_TEAM_SPECTATOR },
    [11] = { account = 0 },
    [12] = { account = 105, broadcaster = true },
}
local thinks = {}
local commands = {}
local setupTimeout
local autoLaunch
local finishCalls = 0
local resetCalls = 0
local gameTime = 0
local transitionTime = 0
local enabledFullRoster = false
local countdown
local countdownUpdates = 0
local panelCreations = {}

local gameMode = {
    GetClassname = function() return "dota_dark_carnival_game_mode" end,
    SetContextThink = function(_, name, callback) thinks[name] = callback end,
    SetPlayerHeroAvailabilityFiltered = function(_, filtered) enabledFullRoster = not filtered end,
}

GameRules = {
    GetGameModeEntity = function() return gameMode end,
    GetGameSessionConfigValue = function(_, key, default) return options[key] or default end,
    GetCustomGameDifficulty = function() return 4 end,
    State_Get = function() return state end,
    GetGameTime = function() return gameTime end,
    GetStateTransitionTime = function() return transitionTime end,
    SetCustomGameSetupTimeout = function(_, seconds) setupTimeout = seconds end,
    SetCustomGameSetupRemainingTime = function(_, seconds) transitionTime = gameTime + seconds end,
    EnableCustomGameSetupAutoLaunch = function(_, enable) autoLaunch = enable end,
    FinishCustomGameSetup = function() finishCalls = finishCalls + 1 end,
    ResetToCustomGameSetup = function()
        resetCalls = resetCalls + 1
        state = DOTA_GAMERULES_STATE_CUSTOM_GAME_SETUP
        transitionTime = gameTime + setupTimeout
    end,
}
PlayerResource = {
    IsValidPlayerID = function(_, id) return players[id] ~= nil end,
    GetTeam = function(_, id) return players[id].team or DOTA_TEAM_GOODGUYS end,
    IsBroadcaster = function(_, id) return players[id].broadcaster == true end,
    GetSteamAccountID = function(_, id) return players[id].account end,
    GetConnectionState = function(_, id) return players[id].connection end,
    GetPlayerLoadedCompletely = function(_, id) return players[id].loaded end,
    GetPlayer = function(_, id)
        local player = players[id]
        return player and player.connection == DOTA_CONNECTION_STATE_CONNECTED and player or nil
    end,
}
CustomGameEventManager = { RegisterListener = function() end }
CustomNetTables = {
    SetTableValue = function(_, name, key, value)
        assert(name == "carnival_session" and key == "camp_loading")
        countdown = value.seconds
        countdownUpdates = countdownUpdates + 1
    end,
}
CustomUI = {
    DynamicHud_Create = function(_, id, name, layout)
        assert(name == "carnival_sessions_camp_loading")
        assert(layout == "file://{resources}/layout/custom_game/carnival_sessions_difficulty.xml")
        panelCreations[id] = (panelCreations[id] or 0) + 1
    end,
}
function LoadKeyValues() return nil end
function GetMapName() return mapName end
function SendToServerConsole(command) commands[#commands + 1] = command end

local function activate()
    thinks = {}
    setupTimeout = nil
    autoLaunch = nil
    finishCalls = 0
    resetCalls = 0
    gameTime = 0
    transitionTime = 0
    countdown = nil
    countdownUpdates = 0
    panelCreations = {}
    dofile("carnival_sessions/scripts/vscripts/addon_game_mode.lua")
    Activate()
end

activate()
assert(setupTimeout == 25)
thinks.carnival_sessions_start()
assert(#commands == 1)
assert(commands[1]:find("customgamemode=carnival_sessions,dark_carnival difficulty=4", 1, true))
options.carnival_roster = assert(commands[1]:match("carnival_roster=(%S+)$"))
assert(options.carnival_roster == "100-3100000000", "Only the host and the disconnected teammate are expected")

mapName = "camp"
state = DOTA_GAMERULES_STATE_WAIT_FOR_PLAYERS_TO_LOAD
players = {
    [3] = { account = 100, connection = DOTA_CONNECTION_STATE_CONNECTED, loaded = true },
    [4] = { account = 104, connection = DOTA_CONNECTION_STATE_CONNECTED, loaded = true },
}
activate()
assert(setupTimeout == 150 and autoLaunch == false and countdown == 150)
local tick = thinks.carnival_sessions_unlock_heroes
assert(tick() == 0 and finishCalls == 0 and countdownUpdates == 1)
state = DOTA_GAMERULES_STATE_CUSTOM_GAME_SETUP
gameTime = 2
transitionTime = gameTime
assert(tick() == 0 and finishCalls == 0 and transitionTime == 150 and countdown == 148,
    "An unrelated player must not release setup, even if the native mode requests an early transition")
assert(panelCreations[3] == 1, "A loaded player can see the countdown")

state = DOTA_GAMERULES_STATE_HERO_SELECTION
assert(tick() == 0 and resetCalls == 1 and setupTimeout == 148,
    "An early native transition returns to setup without restarting the load timeout")
assert(state == DOTA_GAMERULES_STATE_CUSTOM_GAME_SETUP and not enabledFullRoster)
players[8] = { account = 3100000000, connection = DOTA_CONNECTION_STATE_LOADING, loaded = false }
assert(tick() == 0 and finishCalls == 0)
players[8].connection = DOTA_CONNECTION_STATE_CONNECTED
assert(tick() == 0 and finishCalls == 0, "Connected is not the same as fully loaded")
assert(panelCreations[3] == 1, "A loaded player's countdown panel is only created once")
players[8].loaded = true
assert(tick() == 0 and finishCalls == 1 and countdown == 0,
    "Release and hide the countdown after the original teammate finishes loading")
assert(tick() == 0.25 and finishCalls == 1, "Release must be sent only once")
state = DOTA_GAMERULES_STATE_HERO_SELECTION
assert(tick() == nil and enabledFullRoster)

activate()
assert(setupTimeout == 150)
players[8] = nil
tick = thinks.carnival_sessions_unlock_heroes
state = DOTA_GAMERULES_STATE_CUSTOM_GAME_SETUP
gameTime = 150
assert(tick() == 0 and finishCalls == 1 and countdown == 0, "Release setup when the timeout expires")
state = DOTA_GAMERULES_STATE_HERO_SELECTION
assert(tick() == nil and resetCalls == 0, "No reset after the setup timeout")

options.carnival_roster = nil
activate()
assert(setupTimeout == nil and autoLaunch == nil and countdown == nil,
    "Direct and solo camp launches use stock timing")

mapName = "dota"
state = DOTA_GAMERULES_STATE_CUSTOM_GAME_SETUP
players[4] = nil
activate()
thinks.carnival_sessions_start()
assert(#commands == 2 and not commands[2]:find("carnival_roster=", 1, true))

print("Carnival camp loading tests passed")
