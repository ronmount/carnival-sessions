local souvenirs = {}

function souvenirs.load()
    local data = LoadKeyValues("scripts/npc/npc_items_relics.txt") or {}
    local catalog = {}
    for name, definition in pairs(data.DOTAAbilities or data) do
        if type(name) == "string" and name:match("^item_dark_carnival_relic_[a-z0-9_]+$")
            and type(definition) == "table" and tonumber(definition.IsObsolete) ~= 1
            and (tonumber(definition.ItemIsNeutralPassiveDrop) == 1 or tonumber(definition.ItemIsNeutralActiveDrop) == 1) then
            catalog[#catalog + 1] = name
        end
    end
    table.sort(catalog)
    return catalog
end

return souvenirs
