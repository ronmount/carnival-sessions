var campLoadingPicker;
var campStockClock;
var campStockClockVisible;
var showingGym = false;
var gymItemIndex = 0;
var gymItems = [
    ["", "#CarnivalSessionsGymNoItem"],
    ["item_blink", "#DOTA_Tooltip_ability_item_blink"],
    ["item_black_king_bar", "#DOTA_Tooltip_ability_item_black_king_bar"],
    ["item_octarine_core", "#DOTA_Tooltip_ability_item_octarine_core"],
    ["item_heart", "#DOTA_Tooltip_ability_item_heart"]
];

function AttachCampLoadingPanel(panel) {
    if (campLoadingPicker && campLoadingPicker.IsValid()) {
        return;
    }
    for (var root = panel.GetParent(); root; root = root.GetParent()) {
        var picker = root.FindChildTraverse("DarkCarnivalHeroSelect");
        if (picker) {
            panel.SetParent(picker.GetParent());
            campLoadingPicker = picker;
            campStockClock = picker.FindChildrenWithClassTraverse("HeroSelectTimer")[0];
            if (campStockClock) {
                campStockClockVisible = campStockClock.visible;
            }
            return;
        }
    }
}

function UpdateSessionSetup() {
    var panel = $.GetContextPanel();
    var setup = CustomNetTables.GetTableValue("carnival_session", "setup_active");
    var status = CustomNetTables.GetTableValue("carnival_session", "camp_loading");
    var remaining = status ? Number(status.seconds) : 0;
    var waiting = remaining > 0;
    panel.SetHasClass("ChoosingDifficulty", !!(!waiting && setup && Number(setup.active) === 1));
    panel.SetHasClass("WaitingForCamp", waiting);
    if (waiting) {
        AttachCampLoadingPanel(panel);
        var minutes = Math.floor(remaining / 60);
        var seconds = remaining % 60;
        $("#CampLoadingTime").text = minutes + ":" + (seconds < 10 ? "0" : "") + seconds;
    }
    if (campStockClock && campStockClock.IsValid()) {
        campStockClock.visible = waiting ? false : campStockClockVisible;
    }
}

function InitializeSessionSetup() {
    CustomNetTables.SubscribeNetTableListener("carnival_session", function (table, key) {
        if (key === "setup_active" || key === "camp_loading") {
            UpdateSessionSetup();
        }
    });
    UpdateSessionSetup();
    CycleGymItem(0);
    $("#InsanityLevel").text = "6";
    $("#GymDifficulty").text = "6";
    $("#GymLevel").text = "3";
    $("#GymGold").text = "1000";
}

function CycleGymItem(direction) {
    var count = gymItems.length;
    gymItemIndex = (gymItemIndex + direction + count) % count;
    $("#GymItem").text = $.Localize(gymItems[gymItemIndex][1]);
}

function ShowSessionMode(gym) {
    if (showingGym === gym) {
        return;
    }
    showingGym = gym;
    $.GetContextPanel().SetHasClass("GymMode", gym);
    GameEvents.SendCustomGameEventToServer("carnival_sessions_setup_mode", { gym: gym ? 1 : 0 });
}

function ClearGymError() {
    $("#GymSetup").RemoveClass("InvalidGymSetup");
}

function ReadGymNumber(id, minimum, maximum) {
    var entry = $(id);
    var value = Number(entry.text);
    if (!/^[0-9]+$/.test(entry.text) || value < minimum || value > maximum) {
        $("#GymSetup").AddClass("InvalidGymSetup");
        entry.SetFocus();
        return null;
    }
    return value;
}

function StartGym() {
    var difficulty = ReadGymNumber("#GymDifficulty", 1, 99);
    if (difficulty === null) {
        return;
    }
    var level = ReadGymNumber("#GymLevel", 1, 30);
    if (level === null) {
        return;
    }
    var gold = ReadGymNumber("#GymGold", 0, 100000);
    if (gold === null) {
        return;
    }
    GameEvents.SendCustomGameEventToServer("carnival_sessions_start_gym", {
        difficulty: difficulty,
        level: level,
        gold: gold,
        item: gymItems[gymItemIndex][0]
    });
}

function ClearInsanityLevelError() {
    $("#InsanityLevelRow").RemoveClass("InvalidInsanityLevel");
}

function ChooseDifficulty(difficulty) {
    if (difficulty === 6) {
        var level = $("#InsanityLevel").text;
        if (!/^(?:[6-9]|[1-9][0-9])$/.test(level)) {
            $("#InsanityLevelRow").AddClass("InvalidInsanityLevel");
            $("#InsanityLevel").SetFocus();
            return;
        }
        difficulty = Number(level);
    }
    GameEvents.SendCustomGameEventToServer("carnival_sessions_choose_difficulty", { difficulty: difficulty });
}

$.Schedule(0, InitializeSessionSetup);
