local addonName = "carnival_sessions"
local defaultDifficulty = 1
local maxDifficulty = 99
local setupSeconds = 25
local gymSetupSeconds = 180
local campLoadTimeout = 150
local campRosterOption = "carnival_roster"
local starting = false

local function getAddonName()
    local settings = LoadKeyValues("scripts/carnival_sessions.txt")
    local workshopId = settings and tostring(settings.WorkshopId or "")
    if workshopId and workshopId:match("^[1-9]%d*$") then
        return workshopId
    end

    local sessionAddon = GameRules:GetGameSessionConfigValue("customgamemode", "")
    if type(sessionAddon) == "string" then
        local mountedWorkshop = sessionAddon:match("^([1-9]%d*),dark_carnival$") or sessionAddon:match("^([1-9]%d*)$")
        if mountedWorkshop then
            return mountedWorkshop
        end
    end
    local workshopFromLauncher = GameRules:GetGameSessionConfigValue("carnival_workshop_id", "")
    if workshopFromLauncher:match("^[1-9]%d*$") then
        return workshopFromLauncher
    end
    return addonName
end

local function parseDifficulty(value)
    local difficulty = tonumber(value)
    if difficulty and difficulty >= 1 and difficulty <= maxDifficulty and difficulty % 1 == 0 then
        return difficulty
    end
end

local function getParticipantAccount(playerId)
    if PlayerResource:IsValidPlayerID(playerId) and PlayerResource:GetTeam(playerId) ~= DOTA_TEAM_SPECTATOR
        and not PlayerResource:IsBroadcaster(playerId) then
        local account = PlayerResource:GetSteamAccountID(playerId)
        if account > 0 then
            return account
        end
    end
end

local function getCampRoster()
    local roster = {}
    for playerId = 0, DOTA_MAX_TEAM_PLAYERS - 1 do
        local account = getParticipantAccount(playerId)
        if account and PlayerResource:GetConnectionState(playerId) ~= DOTA_CONNECTION_STATE_ABANDONED then
            roster[#roster + 1] = account
        end
    end
    return roster
end

local function hasLoadedCamp(playerId)
    return PlayerResource:GetConnectionState(playerId) == DOTA_CONNECTION_STATE_CONNECTED
        and PlayerResource:GetPlayerLoadedCompletely(playerId)
end

local function isCampRosterLoaded(expectedAccounts)
    local loadedAccounts = {}
    for playerId = 0, DOTA_MAX_TEAM_PLAYERS - 1 do
        local account = getParticipantAccount(playerId)
        if account and hasLoadedCamp(playerId) then
            loadedAccounts[account] = true
        end
    end
    for _, account in ipairs(expectedAccounts) do
        if not loadedAccounts[account] then
            return false
        end
    end
    return true
end

local function startNativeMode(difficulty, gym)
    if starting then
        return
    end
    starting = true

    -- The last mounted addon supplies the native event's rules and content.
    local nativeAddon = getAddonName()
    local command = "changelevel camp gamemode=19 nomapvalidation=true customgamemode="
        .. nativeAddon .. ",dark_carnival difficulty=" .. difficulty
    if nativeAddon:match("^[1-9]%d*$") then
        command = command .. " carnival_workshop_id=" .. nativeAddon
    end
    if gym then
        local item = gym.item == "" and "none" or gym.item
        command = command .. " carnival_practice=1 carnival_gym_gold=" .. gym.gold
            .. " carnival_gym_level=" .. gym.level .. " carnival_gym_item=" .. item
        if gym.hostAccount then
            command = command .. " carnival_gym_host=" .. gym.hostAccount
        end
    end
    local roster = getCampRoster()
    if #roster > 1 then
        command = command .. " " .. campRosterOption .. "=" .. table.concat(roster, "-")
    end
    print("[Carnival Sessions] Starting " .. (gym and "practice on camp" or "camp") .. " with difficulty " .. difficulty)
    SendToServerConsole(command)
end

local function canChooseSetup(sourceIndex)
    if starting or GameRules:State_Get() ~= DOTA_GAMERULES_STATE_CUSTOM_GAME_SETUP then
        return false
    end

    local player = EntIndexToHScript(sourceIndex)
    return player and (GameRules:PlayerHasCustomGameHostPrivileges(player) or PlayerResource:GetPlayerCount() == 1)
end

local function chooseDifficulty(sourceIndex, event)
    if not canChooseSetup(sourceIndex) then
        return
    end

    local difficulty = parseDifficulty(event.difficulty)
    if difficulty then
        startNativeMode(difficulty)
    end
end

local function chooseGym(sourceIndex, event)
    if not canChooseSetup(sourceIndex) then
        return
    end

    local difficulty = parseDifficulty(event.difficulty)
    local gym = require("carnival_gym").parseSettings(event)
    if difficulty and gym then
        local player = EntIndexToHScript(sourceIndex)
        if player.GetPlayerID then
            gym.hostAccount = getParticipantAccount(player:GetPlayerID())
        end
        startNativeMode(difficulty, gym)
    end
end

function Activate()
    local mapName = GetMapName()
    local gameMode = GameRules:GetGameModeEntity()
    if mapName == "dota" then
        local preset = parseDifficulty(GameRules:GetGameSessionConfigValue("difficulty", ""))
        local runRemaining
        CustomNetTables:SetTableValue("carnival_session", "setup_active", { active = 1 })
        GameRules:SetCustomGameSetupTimeout(setupSeconds)
        GameRules:EnableCustomGameSetupAutoLaunch(false)
        CustomGameEventManager:RegisterListener("carnival_sessions_choose_difficulty", chooseDifficulty)
        CustomGameEventManager:RegisterListener("carnival_sessions_start_gym", chooseGym)
        CustomGameEventManager:RegisterListener("carnival_sessions_setup_mode", function(sourceIndex, event)
            if not canChooseSetup(sourceIndex) then
                return
            end
            local gym = tonumber(event.gym)
            if gym == 1 and not runRemaining then
                local remaining = GameRules:GetStateTransitionTime() - GameRules:GetGameTime()
                runRemaining = remaining > 0 and math.min(remaining, setupSeconds) or setupSeconds
                GameRules:SetCustomGameSetupRemainingTime(gymSetupSeconds)
            elseif gym == 0 and runRemaining then
                GameRules:SetCustomGameSetupRemainingTime(runRemaining)
                runRemaining = nil
            end
        end)
        gameMode:SetContextThink("carnival_sessions_start", function()
            local state = GameRules:State_Get()
            if starting or state == DOTA_GAMERULES_STATE_POST_GAME then
                return
            end
            if state == DOTA_GAMERULES_STATE_HERO_SELECTION
                or (state == DOTA_GAMERULES_STATE_CUSTOM_GAME_SETUP and preset) then
                startNativeMode(preset or defaultDifficulty)
                return
            end
            return 0.25
        end, 0.25)
    elseif mapName == "camp" then
        CustomNetTables:SetTableValue("carnival_session", "setup_active", { active = 0 })
        local modeClass = gameMode:GetClassname()
        print("[Carnival Sessions] Loaded " .. mapName .. " with " .. modeClass
            .. ", difficulty option " .. GameRules:GetGameSessionConfigValue("difficulty", "unset")
            .. ", rules difficulty " .. tostring(GameRules:GetCustomGameDifficulty()))

        if modeClass == "dota_dark_carnival_game_mode" then
            local expectedAccounts = {}
            local roster = GameRules:GetGameSessionConfigValue(campRosterOption, "")
            for account in roster:gmatch("%d+") do
                expectedAccounts[#expectedAccounts + 1] = tonumber(account)
            end
            local waitingForRoster = #expectedAccounts > 1
            local loadDeadline
            local restoredSetup = false
            local displayedSeconds
            local loadingPanels = {}
            local function publishLoadTime(remaining)
                local seconds = math.max(0, math.ceil(remaining))
                if seconds ~= displayedSeconds then
                    displayedSeconds = seconds
                    CustomNetTables:SetTableValue("carnival_session", "camp_loading", { seconds = seconds })
                end
            end
            if waitingForRoster then
                -- The engine's load state can finish before every player reconnects after changelevel.
                GameRules:EnableCustomGameSetupAutoLaunch(false)
                GameRules:SetCustomGameSetupTimeout(campLoadTimeout)
                loadDeadline = GameRules:GetGameTime() + campLoadTimeout
                publishLoadTime(campLoadTimeout)
                print("[Carnival Sessions] Waiting up to " .. campLoadTimeout .. " seconds for "
                    .. #expectedAccounts .. " players to load " .. mapName .. ".")
            end
            gameMode:SetContextThink("carnival_sessions_unlock_heroes", function()
                local state = GameRules:State_Get()
                if state == DOTA_GAMERULES_STATE_POST_GAME then
                    if waitingForRoster then
                        publishLoadTime(0)
                    end
                    return
                end
                if waitingForRoster then
                    local remaining = loadDeadline - GameRules:GetGameTime()
                    publishLoadTime(remaining)
                    if state == DOTA_GAMERULES_STATE_CUSTOM_GAME_SETUP then
                        if remaining <= 0 or isCampRosterLoaded(expectedAccounts) then
                            waitingForRoster = false
                            publishLoadTime(0)
                            if remaining > 0 then
                                print("[Carnival Sessions] All players loaded " .. mapName .. ". Starting hero selection.")
                            end
                            GameRules:FinishCustomGameSetup()
                        elseif GameRules:GetStateTransitionTime() < loadDeadline - 0.25 then
                            GameRules:SetCustomGameSetupRemainingTime(remaining)
                        end
                        if waitingForRoster then
                            for playerId = 0, DOTA_MAX_TEAM_PLAYERS - 1 do
                                if PlayerResource:GetPlayer(playerId) then
                                    if not loadingPanels[playerId] then
                                        loadingPanels[playerId] = true
                                        CustomUI:DynamicHud_Create(playerId, "carnival_sessions_camp_loading",
                                            "file://{resources}/layout/custom_game/carnival_sessions_difficulty.xml", nil)
                                    end
                                else
                                    loadingPanels[playerId] = nil
                                end
                            end
                        end
                        return 0
                    end
                    if state == DOTA_GAMERULES_STATE_HERO_SELECTION and not restoredSetup
                        and remaining > 0 and not isCampRosterLoaded(expectedAccounts) then
                        -- Camp can end setup itself when its smaller reconnect roster is ready.
                        restoredSetup = true
                        GameRules:SetCustomGameSetupTimeout(remaining)
                        GameRules:ResetToCustomGameSetup()
                        return 0
                    end
                end
                if state == DOTA_GAMERULES_STATE_HERO_SELECTION then
                    if waitingForRoster then
                        publishLoadTime(0)
                    end
                    gameMode:SetPlayerHeroAvailabilityFiltered(false)
                    print("[Carnival Sessions] Enabled the full event hero roster for this session.")
                    return
                end
                return waitingForRoster and 0 or 0.25
            end, waitingForRoster and 0 or 0.25)

            local settings = LoadKeyValues("scripts/carnival_sessions.txt")
            local runBonusesEnabled = settings and tonumber(settings.ExperimentalRunBonuses) == 1
            local gym
            if GameRules:GetGameSessionConfigValue("carnival_practice", "0") == "1" then
                local gymModule = require("carnival_gym")
                local item = GameRules:GetGameSessionConfigValue("carnival_gym_item", "none")
                gym = gymModule.parseSettings({
                    gold = GameRules:GetGameSessionConfigValue("carnival_gym_gold", "1000"),
                    level = GameRules:GetGameSessionConfigValue("carnival_gym_level", "3"),
                    item = item == "none" and "" or item,
                }) or gymModule.parseSettings({ gold = 1000, level = 3, item = "" })
                local difficulty = parseDifficulty(GameRules:GetCustomGameDifficulty()) or 6
                local host = GameRules:GetGameSessionConfigValue("carnival_gym_host", "")
                gym.hostAccount = host:match("^[1-9]%d*$") and tonumber(host) or nil
                gym.restart = function()
                    startNativeMode(difficulty, gym)
                end
                gymModule.start(gameMode, gym, runBonusesEnabled)
            end

            if runBonusesEnabled then
                require("carnival_blessing_session").start(gameMode, gym and gym.gold)
            end
        end
    end
end
