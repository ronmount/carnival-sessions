local gym = {}

local allowedItems = {
    [""] = true,
    item_blink = true,
    item_black_king_bar = true,
    item_octarine_core = true,
    item_heart = true,
}

local hudName = "carnival_sessions_gym"
local hudLayout = "file://{resources}/layout/custom_game/carnival_sessions_gym.xml"
local netTable = "carnival_session"
local souvenirsPerChunk = 24

local function parseInteger(value, minimum, maximum)
    local integer = tonumber(value)
    if integer and integer >= minimum and integer <= maximum and integer % 1 == 0 then
        return integer
    end
end

function gym.parseSettings(event)
    if type(event) ~= "table" then
        return
    end

    local item = event.item == nil and "" or event.item
    local gold = parseInteger(event.gold, 0, 100000)
    local level = parseInteger(event.level, 1, 30)
    if gold and level and allowedItems[item] then
        return { gold = gold, level = level, item = item }
    end
end

local function equipHero(playerId, hero, settings, goldFromRunBonuses)
    if not goldFromRunBonuses and settings.gold > 0 then
        PlayerResource:ModifyGold(playerId, settings.gold, true, DOTA_ModifyGold_Unspecified)
    end
    for level = hero:GetLevel() + 1, settings.level do
        hero:HeroLevelUp(false)
    end
    if settings.item ~= "" then
        hero:AddItemByName(settings.item)
    end
    hero:SetHealth(hero:GetMaxHealth())
    hero:SetMana(hero:GetMaxMana())
    print(string.format("[Carnival Sessions] Practice loadout for player %d: level=%d item=%s",
        playerId, hero:GetLevel(), settings.item))
end

local function connectedPlayerId(player)
    if not player or not player.GetPlayerID then
        return
    end
    local id = player:GetPlayerID()
    if PlayerResource:IsValidPlayerID(id) and PlayerResource:GetPlayer(id) == player
        and PlayerResource:GetTeam(id) == DOTA_TEAM_GOODGUYS
        and PlayerResource:GetConnectionState(id) == DOTA_CONNECTION_STATE_CONNECTED
        and not PlayerResource:IsFakeClient(id) then
        return id
    end
end

local function canRestart(player, id, hostAccount)
    return GameRules:PlayerHasCustomGameHostPrivileges(player) or PlayerResource:GetPlayerCount() == 1
        or (hostAccount and PlayerResource:GetSteamAccountID(id) == hostAccount)
end

local function publishSouvenirs(ids)
    local available = {}
    local chunkCount = math.ceil(#ids / souvenirsPerChunk)
    for chunk = 1, chunkCount do
        local items = {}
        local start = (chunk - 1) * souvenirsPerChunk + 1
        for index = start, math.min(start + souvenirsPerChunk - 1, #ids) do
            local id = ids[index]
            items[tostring(index - start + 1)] = id
            available[id] = true
        end
        CustomNetTables:SetTableValue(netTable, "gym_souvenirs_" .. chunk, items)
    end
    CustomNetTables:SetTableValue(netTable, "gym_souvenirs", { chunks = chunkCount })
    return available
end

local function restoreHero(hero)
    hero:SetHealth(hero:GetMaxHealth())
    hero:SetMana(hero:GetMaxMana())
    for index = 0, hero:GetAbilityCount() - 1 do
        local ability = hero:GetAbilityByIndex(index)
        if ability then
            ability:EndCooldown()
        end
    end
    for index = 0, DOTA_ITEM_MAX - 1 do
        local item = hero:GetItemInSlot(index)
        if item then
            item:EndCooldown()
        end
    end
end

function gym.start(gameMode, settings, goldFromRunBonuses)
    local equipped = {}
    local hudPlayers = {}
    local hostFlags = {}
    local grantedSouvenirs = {}
    local availableSouvenirs = publishSouvenirs(require("carnival_gym_souvenirs").load())
    local started = false
    local restarting = false

    CustomGameEventManager:RegisterListener("carnival_sessions_gym_reset", function(sourceIndex)
        local player = EntIndexToHScript(sourceIndex)
        local id = connectedPlayerId(player)
        if not restarting and started and settings.restart and id and canRestart(player, id, settings.hostAccount) then
            restarting = true
            settings.restart()
        end
    end)

    CustomGameEventManager:RegisterListener("carnival_sessions_gym_action", function(sourceIndex, event)
        if restarting or not started or GameRules:State_Get() ~= DOTA_GAMERULES_STATE_GAME_IN_PROGRESS
            or type(event) ~= "table" then
            return
        end

        local player = EntIndexToHScript(sourceIndex)
        local id = connectedPlayerId(player)
        if not id then
            return
        end

        local hero = PlayerResource:GetSelectedHeroEntity(id)
        local action = event.action
        local amount = tonumber(event.amount)
        local souvenir = event.souvenir
        local status = "unavailable"

        if action == "souvenir" and availableSouvenirs[souvenir] then
            if hero and hero:IsAlive() then
                local grants = grantedSouvenirs[id]
                if not grants or grants.hero ~= hero then
                    grants = { hero = hero, ids = {} }
                    grantedSouvenirs[id] = grants
                end
                if grants.ids[souvenir] then
                    status = "already_granted"
                elseif hero:AddItemByName(souvenir) then
                    grants.ids[souvenir] = true
                    status = "ok"
                end
            end
        elseif action == "gold" and amount == 1000 then
            PlayerResource:ModifyGold(id, amount, true, DOTA_ModifyGold_Unspecified)
            status = "ok"
        elseif action == "levels" and (amount == 1 or amount == 5) then
            if hero and hero:IsAlive() then
                for level = hero:GetLevel() + 1, math.min(hero:GetLevel() + amount, 30) do
                    hero:HeroLevelUp(false)
                    status = "ok"
                end
            end
        elseif action == "restore" then
            if hero and hero:IsAlive() then
                restoreHero(hero)
                status = "ok"
            end
        else
            return
        end

        CustomGameEventManager:Send_ServerToPlayer(player, "carnival_sessions_gym_feedback", {
            action = action,
            status = status,
            souvenir = action == "souvenir" and souvenir or nil,
        })
    end)

    gameMode:SetContextThink("carnival_sessions_gym_start", function()
        local state = GameRules:State_Get()
        if restarting or state == DOTA_GAMERULES_STATE_POST_GAME then
            return
        end
        if state ~= DOTA_GAMERULES_STATE_GAME_IN_PROGRESS then
            return 0.25
        end

        local changedHosts = false
        for id = 0, DOTA_MAX_PLAYERS - 1 do
            local player
            local host
            if PlayerResource:IsValidPlayerID(id) and PlayerResource:GetTeam(id) == DOTA_TEAM_GOODGUYS then
                local hero = PlayerResource:GetSelectedHeroEntity(id)
                if hero and hero:IsAlive() then
                    started = true
                    if not equipped[id] then
                        equipped[id] = true
                        equipHero(id, hero, settings, goldFromRunBonuses)
                    end
                end

                if PlayerResource:GetConnectionState(id) == DOTA_CONNECTION_STATE_CONNECTED
                    and not PlayerResource:IsFakeClient(id) then
                    player = PlayerResource:GetPlayer(id)
                end
                if player then
                    host = canRestart(player, id, settings.hostAccount) and 1 or nil
                    if hudPlayers[id] ~= player then
                        hudPlayers[id] = player
                        CustomUI:DynamicHud_Create(id, hudName, hudLayout, nil)
                    end
                end
            end
            if not player then
                hudPlayers[id] = nil
            end
            local key = tostring(id)
            if hostFlags[key] ~= host then
                hostFlags[key] = host
                changedHosts = true
            end
        end
        if changedHosts then
            CustomNetTables:SetTableValue(netTable, "gym_host", hostFlags)
        end
        return 0.25
    end, 0.5)
end

return gym
