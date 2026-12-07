-- Run from the project root: lua tests/carnival_blessing_session_test.lua
package.path = "carnival_sessions/scripts/vscripts/?.lua;" .. package.path

DOTA_MAX_PLAYERS = 4
DOTA_GAMERULES_STATE_HERO_SELECTION = 1
DOTA_GAMERULES_STATE_STRATEGY_TIME = 2
DOTA_GAMERULES_STATE_GAME_IN_PROGRESS = 3
DOTA_GAMERULES_STATE_POST_GAME = 4

local state = DOTA_GAMERULES_STATE_HERO_SELECTION
local selectedHeroes = { [0] = true, [1] = true }
local entities = {}
for playerId = 0, 3 do
    local id = playerId
    entities[100 + id] = { GetPlayerID = function() return id end }
end

function EntIndexToHScript(index)
    return entities[index]
end

GameRules = {
    State_Get = function() return state end,
    SetStrategyTime = function(_, duration) assert(duration > 0) end,
}
PlayerResource = {
    IsValidPlayerID = function(_, id) return id >= 0 and id < 3 end,
    HasSelectedHero = function(_, id) return selectedHeroes[id] == true end,
}

local handlers, net, publications, hud, thinks = {}, {}, {}, {}, {}
CustomGameEventManager = {
    RegisterListener = function(_, name, handler) handlers[name] = handler end,
}
CustomNetTables = {
    SetTableValue = function(_, name, key, value)
        assert(name == "carnival_blessings")
        net[key] = value
        publications[key] = (publications[key] or 0) + 1
    end,
}
CustomUI = {
    DynamicHud_Create = function(_, id) hud[id] = true end,
    DynamicHud_Destroy = function(_, id) hud[id] = nil end,
}

local gameMode = {
    SetContextThink = function(_, name, callback) thinks[name] = callback end,
}
local getCommittedSelection
package.loaded.carnival_blessing_effects = {
    start = function(_, getSelection)
        getCommittedSelection = getSelection
    end,
}

local catalog = require("carnival_blessings")
local trackIndexes = {}
for index, track in ipairs(catalog.tracks) do
    trackIndexes[track.key] = index
end
require("carnival_blessing_session").start(gameMode)
assert(getCommittedSelection, "The session did not initialize native effects")
assert(net.settings.budget == 80 and net.settings.trackCount == 8)
assert(net.player_0 == nil and net.player_1 == nil)
assert(getCommittedSelection(0).cost == 0 and getCommittedSelection(1).cost == 0,
    "Each player must start with an applied empty allocation")
local tick = assert(thinks.carnival_sessions_blessing_selection)
tick()
assert(hud[0] and hud[1] and not hud[2], "Only players with selected heroes may allocate")

local onAction = assert(handlers.carnival_sessions_blessing_action)
local function send(playerId, action, node, claimedId)
    onAction(100 + playerId, {
        action = action,
        node = node and tostring(node),
        PlayerID = claimedId,
    })
end

local function sendRank(playerId, trackIndex, rank)
    local key = "player_" .. playerId
    local revision = net[key].revision
    local count = publications[key]
    onAction(100 + playerId, { action = "rank", track = trackIndex, rank = rank })
    assert(net[key].revision == revision + 1 and publications[key] == count + 1,
        "Each rank action must publish one authoritative generation")
end

local function expectDraft(playerId, expected, cost, mode)
    local allocation = assert(net["player_" .. playerId])
    assert(allocation.cost == cost, "Unexpected allocation cost for player " .. playerId)
    assert(allocation.mode == mode, "Unexpected allocation mode for player " .. playerId)
    local present = 0
    for nodeId, value in pairs(allocation.nodes or {}) do
        assert(expected[tonumber(nodeId)] and value == 1, "Unexpected selected node " .. tostring(nodeId))
        present = present + 1
    end
    local count = 0
    for nodeId in pairs(expected) do
        assert(allocation.nodes[tostring(nodeId)] == 1, "Missing selected node " .. nodeId)
        count = count + 1
    end
    assert(present == count)
end

expectDraft(0, {}, 0, 1)
expectDraft(1, {}, 0, 1)
send(2, "add", catalog.tracks[1].nodes[1].id)
send(3, "add", catalog.tracks[1].nodes[1].id)
send(4, "add", catalog.tracks[1].nodes[1].id)
assert(net.player_2 == nil and net.player_3 == nil and net.player_4 == nil)

local testedNodes = 0
assert(net["track_" .. trackIndexes.resources].nodes[8].description == "#CarnivalSessionsBlessingMaxLifeLimit")
for trackIndex, track in ipairs(catalog.tracks) do
    local published = assert(net["track_" .. trackIndex])
    assert(#published.nodes == 8 and published.title == track.titleToken)
    send(0, "reset")
    local chosen, cost = {}, 0
    for position, node in ipairs(track.nodes) do
        local publicNode = published.nodes[position]
        assert(publicNode.id == node.id and publicNode.cost == node.cost and publicNode.amount == node.value)
        assert(publicNode.previous == (node.prerequisite or 0))

        local nextNode = track.nodes[position + 1]
        assert(publicNode.next == (nextNode and nextNode.id or 0))
        if nextNode then
            send(0, "add", nextNode.id)
            expectDraft(0, chosen, cost, position == 1 and 1 or 2)
        end

        send(0, "add", node.id)
        chosen[node.id] = true
        cost = cost + node.cost
        expectDraft(0, chosen, cost, 2)

        send(0, "add", node.id)
        expectDraft(0, chosen, cost, 2)
        if node.prerequisite then
            send(0, "remove", node.prerequisite)
            expectDraft(0, chosen, cost, 2)
        end

        send(0, "remove", node.id)
        chosen[node.id] = nil
        expectDraft(0, chosen, cost - node.cost, position == 1 and 1 or 2)
        send(0, "add", node.id)
        chosen[node.id] = true
        expectDraft(0, chosen, cost, 2)
        testedNodes = testedNodes + 1
    end
end
assert(testedNodes == 64)
assert(getCommittedSelection(0).cost == 0, "Draft changes must not affect effects")
expectDraft(1, {}, 0, 1)

local shop = catalog.tracks[trackIndexes.shop]
local firstShop = shop.nodes[1].id
local firstResource = catalog.tracks[trackIndexes.resources].nodes[1].id
send(0, "reset")
send(0, "add", firstShop, 1)
expectDraft(0, { [firstShop] = true }, 1, 2)
expectDraft(1, {}, 0, 1)
send(0, "apply", nil, 1)
expectDraft(0, { [firstShop] = true }, 1, 1)
assert(getCommittedSelection(0).totals[33] == 25)
assert(getCommittedSelection(1).cost == 0, "Claimed PlayerID must not alter another player")
send(0, "remove", firstShop)
expectDraft(0, {}, 0, 2)
send(0, "add", firstResource)
expectDraft(0, { [firstResource] = true }, 1, 2)
assert(getCommittedSelection(0).totals[33] == 25 and not getCommittedSelection(0).totals[55])
send(0, "remove", firstResource)
send(0, "add", firstShop)
expectDraft(0, { [firstShop] = true }, 1, 1)
send(1, "add", firstResource, 0)
send(1, "apply", nil, 0)
expectDraft(0, { [firstShop] = true }, 1, 1)
expectDraft(1, { [firstResource] = true }, 1, 1)
assert(getCommittedSelection(1).totals[55] == 3)

send(0, "reset")
expectDraft(0, {}, 0, 2)
assert(getCommittedSelection(0).totals[33] == 25, "Reset must leave committed effects intact")
local beforeObsoleteAction = net.player_0.revision
send(0, "profile")
assert(net.player_0.revision == beforeObsoleteAction and getCommittedSelection(0).totals[33] == 25)
expectDraft(0, {}, 0, 2)
expectDraft(1, { [firstResource] = true }, 1, 1)
send(0, "apply")
expectDraft(0, {}, 0, 1)
assert(getCommittedSelection(0).cost == 0, "An explicitly applied empty draft is a custom allocation")

sendRank(0, tostring(trackIndexes.shop), "5")
local chosenShopNodes = {}
for position = 1, 5 do
    chosenShopNodes[shop.nodes[position].id] = true
end
expectDraft(0, chosenShopNodes, 8, 2)
sendRank(0, trackIndexes.resources, 1)
local chosenWithResource = { [firstResource] = true }
for nodeId in pairs(chosenShopNodes) do
    chosenWithResource[nodeId] = true
end
expectDraft(0, chosenWithResource, 9, 2)
sendRank(0, trackIndexes.shop, 2)
local firstTwoShopNodes = { [shop.nodes[1].id] = true, [shop.nodes[2].id] = true, [firstResource] = true }
expectDraft(0, firstTwoShopNodes, 3, 2)
send(0, "apply")
sendRank(0, trackIndexes.shop, 2)
expectDraft(0, firstTwoShopNodes, 3, 1)
local committedRank = assert(getCommittedSelection(0))
assert(committedRank.cost == 3 and committedRank.totals[55] == 3)

sendRank(0, trackIndexes.shop, -1)
sendRank(0, trackIndexes.shop, #shop.nodes + 1)
sendRank(0, trackIndexes.shop, 1.5)
sendRank(0, trackIndexes.shop, nil)
sendRank(0, trackIndexes.shop, {})
sendRank(0, 0, 1)
sendRank(0, #catalog.tracks + 1, 1)
sendRank(0, "not a track", 1)
expectDraft(0, firstTwoShopNodes, 3, 1)

sendRank(0, trackIndexes.shop, 0)
expectDraft(0, { [firstResource] = true }, 1, 2)
assert(getCommittedSelection(0) == committedRank)
send(0, "clear_run", nil, 1)
expectDraft(0, {}, 0, 1)
local cleared = assert(getCommittedSelection(0), "Clearing must commit a run without profile upgrades")
assert(cleared.cost == 0 and #cleared.nodeIds == 0 and next(cleared.totals) == nil)
expectDraft(1, { [firstResource] = true }, 1, 1)
assert(getCommittedSelection(1).totals[55] == 3)

state = DOTA_GAMERULES_STATE_STRATEGY_TIME
local loadout = { shop = 8, resources = 8, survival = 4, attack = 8, spells = 8 }
local chosen = {}
for index, track in ipairs(catalog.tracks) do
    local rank = loadout[track.key]
    if rank then
        sendRank(0, index, rank)
        for position = 1, rank do
            chosen[track.nodes[position].id] = true
        end
    end
end
expectDraft(0, chosen, 80, 2)
local firstPower = catalog.tracks[trackIndexes.power].nodes[1]
assert(firstPower.cost == 1 and not firstPower.prerequisite)
send(0, "add", firstPower.id)
sendRank(0, trackIndexes.power, 1)
sendRank(0, trackIndexes.survival, 5)
expectDraft(0, chosen, 80, 2)
send(0, "apply")
expectDraft(0, chosen, 80, 1)
local committed = assert(getCommittedSelection(0))
assert(committed.cost == 80 and #committed.nodeIds == 36)
assert(committed.totals[33] == 100 and committed.totals[49] == 15 and committed.totals[70] == 80)
assert(committed.totals[47] == 1 and committed.totals[79] == 1)
assert(getCommittedSelection(1).cost == 1)

state = DOTA_GAMERULES_STATE_GAME_IN_PROGRESS
tick()
assert(not hud[0] and not hud[1] and net.player_0.open == 0 and net.player_1.open == 0)
local revision = net.player_0.revision
send(0, "profile")
send(0, "reset")
send(0, "clear_run")
onAction(100, { action = "rank", track = trackIndexes.shop, rank = 0 })
assert(net.player_0.revision == revision and getCommittedSelection(0) == committed)
print("Blessing session passed: 64 nodes, rank changes, 80-point budget, 2 players, and clear run.")
