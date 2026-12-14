var gymSouvenirRows = [];
var gymSouvenirsLoaded = false;
var gymSelectedSouvenir = null;

function InitGymControls() {
    CustomNetTables.SubscribeNetTableListener("carnival_session", function (table, key) {
        if (key === "gym_host") {
            UpdateGymHost();
        } else if (key === "gym_souvenirs" || key.indexOf("gym_souvenirs_") === 0) {
            if ($.GetContextPanel().BHasClass("GymDrawerOpen")) {
                LoadGymSouvenirs();
            }
        }
    });
    GameEvents.Subscribe("carnival_sessions_gym_feedback", ShowGymFeedback);
    UpdateGymHost();
    FilterGymSouvenirs();
}

function SetGymDrawerOpen(open) {
    $.GetContextPanel().SetHasClass("GymDrawerOpen", open);
    if (open) {
        UpdateGymHost();
        LoadGymSouvenirs();
    } else {
        $.DispatchEvent("DOTAHideAbilityTooltip");
    }
}

function UpdateGymHost() {
    var hosts = CustomNetTables.GetTableValue("carnival_session", "gym_host");
    $.GetContextPanel().SetHasClass("GymHost", Boolean(hosts && Number(hosts[Game.GetLocalPlayerID()]) === 1));
}

function GymSouvenirShortName(id) {
    var name = id.replace(/^item_dark_carnival_relic_/, "").replace(/_/g, " ");
    return name.charAt(0).toUpperCase() + name.slice(1);
}

function GymSouvenirName(id) {
    var token = "#DOTA_Tooltip_Ability_" + id;
    var name = $.Localize(token);
    return name && name !== token && name !== token.slice(1) ? name : GymSouvenirShortName(id);
}

function LoadGymSouvenirs() {
    if (gymSouvenirsLoaded) {
        return;
    }

    var metadata = CustomNetTables.GetTableValue("carnival_session", "gym_souvenirs");
    if (!metadata) {
        return;
    }

    var entries = [];
    for (var index = 1; index <= Number(metadata.chunks); index++) {
        var chunk = CustomNetTables.GetTableValue("carnival_session", "gym_souvenirs_" + index);
        if (!chunk) {
            return;
        }
        Object.keys(chunk).forEach(function (key) {
            var id = chunk[key];
            var name = GymSouvenirName(id);
            entries.push({ id: id, name: name, sortName: name.toLowerCase() });
        });
    }

    entries.sort(function (first, second) {
        if (first.sortName === second.sortName) {
            return 0;
        }
        return first.sortName < second.sortName ? -1 : 1;
    });

    var list = $("#GymSouvenirList");
    gymSouvenirRows = entries.map(function (entry) {
        var button = $.CreatePanel("Button", list, "");
        var icon = $.CreatePanel("DOTAAbilityImage", button, "", {
            abilityname: entry.id,
            showtooltip: true,
            scaling: "stretch-to-cover-preserve-aspect"
        });
        var label = $.CreatePanel("Label", button, "");
        button.AddClass("GymSouvenirRow");
        icon.AddClass("GymSouvenirIcon");
        label.text = entry.name;
        entry.button = button;
        entry.search = (entry.name + " " + GymSouvenirShortName(entry.id) + " " + entry.id).toLowerCase();
        button.SetPanelEvent("onactivate", function () { SelectGymSouvenir(entry); });
        return entry;
    });
    gymSouvenirsLoaded = true;
    FilterGymSouvenirs();
}

function FilterGymSouvenirs() {
    var query = $("#GymSouvenirSearch").text.trim().toLowerCase();
    var hasResults = false;
    gymSouvenirRows.forEach(function (entry) {
        var matches = entry.search.indexOf(query) !== -1;
        entry.button.SetHasClass("GymSouvenirFiltered", !matches);
        hasResults = hasResults || matches;
        if (!matches && gymSelectedSouvenir === entry) {
            SelectGymSouvenir(null);
        }
    });
    $.GetContextPanel().SetHasClass("GymListEmpty", !hasResults);
    if (!hasResults) {
        var token = !gymSouvenirsLoaded ? "#CarnivalSessionsGymSouvenirLoading" : gymSouvenirRows.length
            ? "#CarnivalSessionsGymSouvenirEmpty" : "#CarnivalSessionsGymSouvenirUnavailable";
        $("#GymSouvenirEmpty").text = $.Localize(token);
    }
}

function SelectGymSouvenir(entry) {
    if (gymSelectedSouvenir) {
        gymSelectedSouvenir.button.RemoveClass("GymSouvenirSelected");
    }
    gymSelectedSouvenir = entry;
    if (entry) {
        entry.button.AddClass("GymSouvenirSelected");
    }
    $("#GymGiveSouvenir").enabled = Boolean(entry);
}

function GiveGymSouvenir() {
    if (gymSelectedSouvenir) {
        GameEvents.SendCustomGameEventToServer("carnival_sessions_gym_action", {
            action: "souvenir",
            souvenir: gymSelectedSouvenir.id
        });
    }
}

function SendGymAction(action, amount) {
    var payload = { action: action };
    if (amount !== undefined) {
        payload.amount = amount;
    }
    GameEvents.SendCustomGameEventToServer("carnival_sessions_gym_action", payload);
}

function ShowGymFeedback(result) {
    var label = $("#GymActionStatus");
    var token = "#CarnivalSessionsGymActionUnavailable";
    if (result.status === "already_granted") {
        token = "#CarnivalSessionsGymActionDuplicate";
    } else if (result.status === "ok") {
        var successTokens = {
            souvenir: "#CarnivalSessionsGymActionSouvenir",
            gold: "#CarnivalSessionsGymActionGold",
            levels: "#CarnivalSessionsGymActionLevels",
            restore: "#CarnivalSessionsGymActionRestored"
        };
        token = successTokens[result.action] || token;
        if (result.action === "souvenir" && result.souvenir) {
            label.SetDialogVariable("souvenir", GymSouvenirName(result.souvenir));
        }
    }
    label.SetHasClass("GymStatusError", result.status !== "ok");
    label.text = $.Localize(token, label);
}

$.Schedule(0, InitGymControls);
