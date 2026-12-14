local catalog = require("carnival_blessings")
local effects = require("carnival_blessing_effects")

local session = {}
local tableName = "carnival_blessings"
local players = {}

local function publishCatalog()
    for index, track in ipairs(catalog.tracks) do
        local nodes = {}
        for position, node in ipairs(track.nodes) do
            local localization = "#DOTA_LabyrinthBlessing_" .. node.blessingType
            local nextNode = track.nodes[position + 1]
            nodes[position] = {
                id = node.id,
                cost = node.cost,
                amount = node.value,
                name = localization .. "_Name:f",
                description = node.descriptionToken or localization .. "_Desc:f",
                previous = node.prerequisite or 0,
                next = nextNode and nextNode.id or 0,
            }
        end
        CustomNetTables:SetTableValue(tableName, "track_" .. index, { title = track.titleToken, nodes = nodes })
    end
    CustomNetTables:SetTableValue(tableName, "settings", { budget = catalog.budget, trackCount = #catalog.tracks })
end

local function getPlayerAllocation(playerId)
    if not players[playerId] then
        local empty = catalog.validateSelection({})
        players[playerId] = { revision = 0, open = false, selection = empty, applied = empty }
    end
    return players[playerId]
end

local function sameSelection(first, second)
    if #first.nodeIds ~= #second.nodeIds then
        return false
    end
    for index, nodeId in ipairs(first.nodeIds) do
        if second.nodeIds[index] ~= nodeId then
            return false
        end
    end
    return true
end

local function publishAllocation(playerId, allocation)
    local nodes = {}
    for _, nodeId in ipairs(allocation.selection.nodeIds) do
        nodes[tostring(nodeId)] = 1
    end
    CustomNetTables:SetTableValue(tableName, "player_" .. playerId, {
        open = allocation.open and 1 or 0,
        revision = allocation.revision,
        cost = allocation.selection.cost,
        nodes = nodes,
        mode = sameSelection(allocation.applied, allocation.selection) and 1 or 2,
    })
end

local function acceptingAllocations()
    local state = GameRules:State_Get()
    return state == DOTA_GAMERULES_STATE_HERO_SELECTION or state == DOTA_GAMERULES_STATE_STRATEGY_TIME
end

local function selectionAtRank(selection, trackIndex, rank)
    local track = catalog.tracks[tonumber(trackIndex)]
    rank = tonumber(rank)
    if not track or not rank or rank < 0 or rank > #track.nodes or rank % 1 ~= 0 then
        return selection
    end

    local replaced = {}
    for _, node in ipairs(track.nodes) do
        replaced[node.id] = true
    end
    local candidate = {}
    for _, nodeId in ipairs(selection.nodeIds) do
        if not replaced[nodeId] then
            candidate[#candidate + 1] = nodeId
        end
    end
    for position = 1, rank do
        candidate[#candidate + 1] = track.nodes[position].id
    end

    return catalog.validateSelection(candidate) or selection
end

local function changeAllocation(sourceIndex, event)
    local player = EntIndexToHScript(sourceIndex)
    if not player or not player.GetPlayerID or not acceptingAllocations() then
        return
    end
    local playerId = player:GetPlayerID()
    if not PlayerResource:IsValidPlayerID(playerId) or not PlayerResource:HasSelectedHero(playerId) then
        return
    end
    local allocation = getPlayerAllocation(playerId)
    if event.action == "apply" then
        allocation.applied = allocation.selection
    elseif event.action == "reset" or event.action == "clear_run" then
        allocation.selection = catalog.validateSelection({})
        if event.action == "clear_run" then
            allocation.applied = allocation.selection
        end
    elseif event.action == "rank" then
        allocation.selection = selectionAtRank(allocation.selection, event.track, event.rank)
    elseif event.action == "add" or event.action == "remove" then
        local nodeId = tonumber(event.node)
        if nodeId and catalog.nodesById[nodeId] then
            local candidate = {}
            for _, currentId in ipairs(allocation.selection.nodeIds) do
                if event.action == "add" or currentId ~= nodeId then
                    candidate[#candidate + 1] = currentId
                end
            end
            if event.action == "add" then
                candidate[#candidate + 1] = nodeId
            end
            allocation.selection = catalog.validateSelection(candidate) or allocation.selection
        end
    else
        return
    end
    allocation.revision = allocation.revision + 1
    publishAllocation(playerId, allocation)
end

function session.start(gameMode, practiceGold)
    players = {}
    GameRules:SetStrategyTime(90)
    publishCatalog()
    CustomGameEventManager:RegisterListener("carnival_sessions_blessing_action", changeAllocation)
    gameMode:SetContextThink("carnival_sessions_blessing_selection", function()
        local state = GameRules:State_Get()
        if state == DOTA_GAMERULES_STATE_GAME_IN_PROGRESS or state == DOTA_GAMERULES_STATE_POST_GAME then
            for id, allocation in pairs(players) do
                if allocation.open then
                    allocation.open = false
                    publishAllocation(id, allocation)
                    CustomUI:DynamicHud_Destroy(id, "carnival_sessions_run_bonuses")
                end
            end
            return
        end
        if acceptingAllocations() then
            for id = 0, DOTA_MAX_PLAYERS - 1 do
                if PlayerResource:IsValidPlayerID(id) and PlayerResource:HasSelectedHero(id) then
                    local allocation = getPlayerAllocation(id)
                    if not allocation.open then
                        allocation.open = true
                        publishAllocation(id, allocation)
                        CustomUI:DynamicHud_Create(id, "carnival_sessions_run_bonuses",
                            "file://{resources}/layout/custom_game/carnival_sessions_blessings.xml", nil)
                        print("[Carnival Sessions] Run bonuses available for player " .. id)
                    end
                end
            end
        end
        return 0.2
    end, 0.2)

    effects.start(gameMode, function(playerId) return getPlayerAllocation(playerId).applied end, practiceGold)
end

return session
