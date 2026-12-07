var campLoadingPicker;
var campStockClock;
var campStockClockVisible;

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
    var status = CustomNetTables.GetTableValue("carnival_session", "camp_loading");
    var remaining = status ? Number(status.seconds) : 0;
    var waiting = remaining > 0;
    var map = Game.GetMapInfo();
    panel.SetHasClass("ChoosingDifficulty", !!(!waiting && map && map.map_name === "dota"));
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
        if (key === "camp_loading") {
            UpdateSessionSetup();
        }
    });
    UpdateSessionSetup();
}

function ChooseDifficulty(difficulty) {
    GameEvents.SendCustomGameEventToServer("carnival_sessions_choose_difficulty", { difficulty: difficulty });
}
