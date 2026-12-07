function UpdateSessionSetup() {
    var panel = $.GetContextPanel();
    var map = Game.GetMapInfo();
    panel.SetHasClass("ChoosingDifficulty", !!(map && map.map_name === "dota"));

    var status = CustomNetTables.GetTableValue("carnival_session", "camp_loading");
    var remaining = status ? Number(status.seconds) : 0;
    var waiting = !!(map && map.map_name === "camp" && remaining > 0);
    panel.SetHasClass("WaitingForCamp", waiting);
    if (waiting) {
        var minutes = Math.floor(remaining / 60);
        var seconds = remaining % 60;
        $("#CampLoadingTime").text = minutes + ":" + (seconds < 10 ? "0" : "") + seconds;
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
