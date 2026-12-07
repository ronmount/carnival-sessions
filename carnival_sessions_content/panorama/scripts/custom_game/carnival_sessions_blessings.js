var runBlessingTable = "carnival_blessings";
var runBlessingSettings;
var runBlessingPlayer;
var runBlessingRows = [];
var runBlessingRequest = 0;
var runBlessingDetail;
var runBlessingStockButton;
var runBlessingStockVisible;
var runBlessingStockOverlay;
var runBlessingStockOverlayVisible;
var runBlessingOpenButton;

function InitRunBlessings() {
    CustomNetTables.SubscribeNetTableListener(runBlessingTable, RefreshRunBlessings);
    var panel = $.GetContextPanel();
    runBlessingOpenButton = $("#RunBlessingsOpen");
    for (var root = panel.GetParent(); root; root = root.GetParent()) {
        var picker = root.FindChildTraverse("DarkCarnivalHeroSelect");
        if (picker) {
            // Dynamic HUD elements normally sit behind the native strategy screen.
            panel.SetParent(picker.GetParent());
            runBlessingStockButton = picker.FindChildTraverse("BlessingsButton");
            runBlessingStockOverlay = picker.FindChildTraverse("BlessingsOverlay");
            break;
        }
    }
    RefreshRunBlessings();
}

function UpdateRunBlessingOpener(available) {
    if (!runBlessingStockButton || !runBlessingStockButton.IsValid()) {
        return;
    }
    var inHeroPicker = runBlessingOpenButton.BHasClass("InHeroPicker");
    var stockOverlayValid = runBlessingStockOverlay && runBlessingStockOverlay.IsValid();
    if (available && !inHeroPicker) {
        var parent = runBlessingStockButton.GetParent();
        runBlessingStockVisible = runBlessingStockButton.visible;
        if (stockOverlayValid) {
            runBlessingStockOverlayVisible = runBlessingStockOverlay.visible;
        }
        runBlessingOpenButton.SetParent(parent);
        parent.MoveChildBefore(runBlessingOpenButton, runBlessingStockButton);
        runBlessingOpenButton.AddClass("InHeroPicker");
        runBlessingOpenButton.SetPanelEvent("onactivate", ToggleRunBlessingsFromButton);
    } else if (!available && inHeroPicker) {
        runBlessingStockButton.visible = runBlessingStockVisible;
        if (stockOverlayValid) {
            runBlessingStockOverlay.visible = runBlessingStockOverlayVisible;
        }
        runBlessingOpenButton.SetParent($.GetContextPanel());
        runBlessingOpenButton.RemoveClass("InHeroPicker");
    }
    if (available) {
        runBlessingStockButton.visible = false;
        if (stockOverlayValid) {
            runBlessingStockOverlay.visible = false;
        }
    }
}

function RefreshRunBlessings() {
    var id = Game.GetLocalPlayerID();
    runBlessingSettings = CustomNetTables.GetTableValue(runBlessingTable, "settings");
    runBlessingPlayer = CustomNetTables.GetTableValue(runBlessingTable, "player_" + id);
    var available = Boolean(runBlessingSettings && runBlessingPlayer && runBlessingPlayer.open === 1);
    if (available && runBlessingRows.length === 0) {
        available = LoadRunBlessingTracks();
    }
    $.GetContextPanel().SetHasClass("Available", available);
    UpdateRunBlessingOpener(available);
    if (!available) {
        ToggleRunBlessings(false);
        return;
    }

    var remaining = runBlessingSettings.budget - runBlessingPlayer.cost;
    var balance = $("#RunBlessingsBalance");
    balance.SetDialogVariableInt("remaining", remaining);
    balance.SetDialogVariableInt("budget", runBlessingSettings.budget);
    UpdateRunBlessingRows();
}

function ToggleRunBlessingsFromButton() {
    ToggleRunBlessings(!$.GetContextPanel().BHasClass("DrawerOpen"));
}

function ToggleRunBlessings(open) {
    $.GetContextPanel().SetHasClass("DrawerOpen", open);
}

function LoadRunBlessingTracks() {
    var tracks = [];
    for (var index = 1; index <= runBlessingSettings.trackCount; index++) {
        var track = CustomNetTables.GetTableValue(runBlessingTable, "track_" + index);
        if (!track) {
            return false;
        }
        tracks.push(track);
    }
    var grid = $("#RunBlessingsTracks");
    runBlessingRows = tracks.map(function (track, index) {
        var row = $.CreatePanel("Panel", grid, "");
        row.AddClass("BlessingBranch");
        var title = $.CreatePanel("Label", row, "");
        title.AddClass("BlessingBranchTitle");
        title.text = $.Localize(track.title);
        var levels = $.CreatePanel("Panel", row, "");
        levels.AddClass("BlessingLevels");
        var entries = [CreateRunBlessingLevel(levels, index + 1, 0, null, 0)];
        var cost = 0;
        Object.keys(track.nodes).sort(function (a, b) { return Number(a) - Number(b); }).forEach(function (key) {
            var node = track.nodes[key];
            cost += node.cost;
            entries.push(CreateRunBlessingLevel(levels, index + 1, entries.length, node, cost));
        });
        return { entries: entries, active: 0 };
    });
    return true;
}

function CreateRunBlessingLevel(parent, track, rank, node, cost) {
    var button = $.CreatePanel("Button", parent, "");
    button.AddClass("BlessingLevel");
    var rankLabel = $.CreatePanel("Label", button, "");
    rankLabel.AddClass("BlessingRank");
    rankLabel.text = String(rank);
    if (node) {
        var costLabel = $.CreatePanel("Label", button, "");
        costLabel.AddClass("BlessingNodeCost");
        costLabel.text = String(node.cost);
    } else {
        button.AddClass("ClearBranch");
    }

    var entry = { button: button, track: track, rank: rank, node: node, cost: cost, available: false };
    function inspectLevel() {
        runBlessingDetail = entry;
        UpdateRunBlessingDetail();
    }
    button.SetPanelEvent("onmouseover", inspectLevel);
    button.SetPanelEvent("onfocus", inspectLevel);
    button.SetPanelEvent("onactivate", function () {
        inspectLevel();
        if (entry.available) {
            SendRunBlessingAction("rank", track, rank);
        }
    });
    return entry;
}

function UpdateRunBlessingDetail() {
    var entry = runBlessingDetail;
    if (!entry) {
        return;
    }
    var row = runBlessingRows[entry.track - 1];
    var points = entry.cost - row.entries[row.active].cost;
    var title = $("#RunBlessingsDetailTitle");
    var description = $("#RunBlessingsDetailText");
    var cost = $("#RunBlessingsDetailCost");
    if (entry.node) {
        title.text = $.Localize(entry.node.name);
        description.SetDialogVariable("instance_amount", String(entry.node.amount));
        description.SetDialogVariableInt("instance_amount_count", entry.node.amount);
        description.SetDialogVariableInt("instance_cost", entry.node.cost);
        description.text = $.Localize(entry.node.description, description);
    } else {
        title.text = $.Localize("#CarnivalSessionsBlessingRankZero");
        description.text = "";
    }
    var text = points > 0 ? "#CarnivalSessionsBlessingRankBuy" : "#CarnivalSessionsBlessingRankRefund";
    cost.SetDialogVariableInt("points", Math.abs(points));
    cost.text = $.Localize(points === 0 ? "#CarnivalSessionsBlessingRankCurrent" : text, cost);
}

function UpdateRunBlessingRows() {
    var selected = runBlessingPlayer.nodes || {};
    var remaining = runBlessingSettings.budget - runBlessingPlayer.cost;
    var pending = runBlessingRequest > runBlessingPlayer.revision;
    var hasChanges = runBlessingPlayer.mode === 2;
    $("#RunBlessingsReset").enabled = !pending && (runBlessingPlayer.cost > 0 || hasChanges);
    $("#RunBlessingsApply").enabled = !pending && hasChanges;
    var status = $("#RunBlessingsStatus");
    status.text = hasChanges ? $.Localize("#CarnivalSessionsBlessingUnapplied")
        : runBlessingPlayer.cost > 0 ? $.Localize("#CarnivalSessionsBlessingApplied") : "";

    runBlessingRows.forEach(function (row) {
        row.active = 0;
        row.entries.forEach(function (entry) {
            if (entry.node && selected[entry.node.id] === 1) {
                row.active = entry.rank;
            }
        });
        var spent = row.entries[row.active].cost;
        row.entries.forEach(function (entry) {
            var current = entry.rank === row.active;
            var overBudget = entry.cost - spent > remaining;
            entry.available = !pending && !current && !overBudget;
            entry.button.SetHasClass("Purchased", entry.rank > 0 && entry.rank <= row.active);
            entry.button.SetHasClass("Current", current);
            entry.button.SetHasClass("OverBudget", overBudget);
        });
    });
    UpdateRunBlessingDetail();
}

function SendRunBlessingAction(action, track, rank) {
    if (!runBlessingPlayer || runBlessingPlayer.open !== 1 || runBlessingRequest > runBlessingPlayer.revision) {
        return;
    }
    var request = runBlessingPlayer.revision + 1;
    runBlessingRequest = request;
    UpdateRunBlessingRows();
    var payload = { action: action };
    if (action === "rank") {
        payload.track = track;
        payload.rank = rank;
    }
    GameEvents.SendCustomGameEventToServer("carnival_sessions_blessing_action", payload);
    $.Schedule(2, function () {
        if (runBlessingRequest === request && runBlessingPlayer && runBlessingPlayer.revision < request) {
            runBlessingRequest = runBlessingPlayer.revision;
            UpdateRunBlessingRows();
        }
    });
}
