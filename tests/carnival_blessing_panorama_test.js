// Append only to the fixture add-on's compiled input. Never include in a Workshop build.
(function () {
    var startedAt = Game.GetGameTime();
    var roots = [48, 29, 121, 58, 125, 7, 13, 77];
    var selectedNodes = {};
    var steps = [];

    function check(condition, message) {
        if (!condition) {
            throw new Error(message);
        }
    }

    function enqueueRank(index, rank, collect) {
        steps.push(function () {
            var entry = runBlessingRows[index].entries[rank];
            check(entry.available, "Rank unavailable: " + index + "/" + rank);
            SendRunBlessingAction("rank", index + 1, rank);
        });
        steps.push(function () {
            var row = runBlessingRows[index];
            check(row.active === rank, "Rank not applied: " + index + "/" + rank);
            row.entries.slice(1).forEach(function (entry) {
                check(entry.button.BHasClass("Purchased") === (entry.rank <= rank), "Wrong selection state");
                if (collect && entry.rank <= rank) {
                    selectedNodes[entry.node.id] = true;
                }
            });
        });
    }

    function continueTest() {
        try {
            check(Game.GetGameTime() - startedAt < 75, "Timed out reaching nodes");
            if (runBlessingRequest <= runBlessingPlayer.revision && steps.length) {
                steps.shift()();
            }
            if (steps.length) {
                $.Schedule(0.055, continueTest);
            }
        } catch (error) {
            $.Msg("[Carnival Grid] FAIL " + error);
        }
    }

    function start() {
        if (runBlessingRows.length !== 8 || !runBlessingPlayer || runBlessingPlayer.open !== 1) {
            if (Game.GetGameTime() - startedAt < 20) {
                $.Schedule(0.2, start);
            }
            return;
        }
        try {
            check(runBlessingPlayer.cost === 0 && runBlessingPlayer.mode === 1, "Wrong initial state");
            check(runBlessingStockButton && !runBlessingStockButton.visible, "The native button still shows");
            check(runBlessingStockOverlay && !runBlessingStockOverlay.visible, "The native overlay is still available");
            check(runBlessingOpenButton.GetParent() === runBlessingStockButton.GetParent(), "The opener is in the wrong slot");
            check(!$("#RunBlessingsApply").enabled, "Empty applied allocation should not need confirmation");
            ToggleRunBlessings(true);
            roots.forEach(function (id, index) {
                var row = runBlessingRows[index];
                check(row.entries.length === 9 && row.entries[1].node.id === id, "Wrong native branch order");
                enqueueRank(index, 8, true);
                enqueueRank(index, 3, false);
                enqueueRank(index, 0, false);
            });
            enqueueRank(1, 8, false);
            enqueueRank(2, 8, false);
            enqueueRank(3, 8, false);
            enqueueRank(4, 4, false);
            enqueueRank(5, 8, false);
            steps.push(function () {
                check(Object.keys(selectedNodes).length === 64, "Incomplete grid");
                check(runBlessingPlayer.cost === 80 && runBlessingPlayer.mode === 2, "Wrong cost before apply");
                check($("#RunBlessingsApply").enabled, "Draft cannot be applied");
                check(!runBlessingRows[0].entries[1].available, "Budget overflow available");
                SendRunBlessingAction("apply");
            });
            steps.push(function () {
                check(runBlessingPlayer.mode === 1, "Apply was not acknowledged");
                check(!$("#RunBlessingsApply").enabled, "Allocation requires a second confirmation");
                SendRunBlessingAction("clear_run");
            });
            steps.push(function () {
                check(runBlessingPlayer.mode === 1 && runBlessingPlayer.cost === 0, "Empty run was not committed");
                $.Msg("[Carnival Grid] PASS native branch order, hidden stock overlay, 64/64 via bulk ranks, refunds, exact 80, one confirmation and empty run");
            });
            continueTest();
        } catch (error) {
            $.Msg("[Carnival Grid] FAIL " + error);
        }
    }

    $.Schedule(0.2, start);
})();
