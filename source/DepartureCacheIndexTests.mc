import Toybox.Lang;
import Toybox.Test;

// Monkey C compares arrays by reference, so compare the ids themselves.
(:debug)
function sameIds(expected as Array<Number>, actual as Object?) as Boolean {
    if (!(actual instanceof Array) || (actual as Array).size() != expected.size()) {
        return false;
    }
    for (var i = 0; i < expected.size(); i++) {
        if ((actual as Array)[i] != expected[i]) {
            return false;
        }
    }
    return true;
}

(:test)
function testDepartureCacheIndexStartsFromNothing(logger as Logger) as Boolean {
    var inputs = [null, "junk", 5, {} as Dictionary, [] as Array];
    for (var i = 0; i < inputs.size(); i++) {
        var update = DepartureCacheIndex.update(inputs[i], 53090, 3);
        Test.assertMessage(sameIds([53090], update["keys"]), "keys " + i);
        Test.assertEqualMessage(0, (update["evicted"] as Array).size(), "nothing evicted " + i);
        Test.assertMessage(update["changed"] as Boolean, "changed " + i);
    }
    return true;
}

(:test)
function testDepartureCacheIndexKeepsNewestAndEvictsOldest(logger as Logger) as Boolean {
    var update = DepartureCacheIndex.update([1001, 1002, 1003] as Array, 1004, 3);
    Test.assertMessage(sameIds([1002, 1003, 1004], update["keys"]), "newest kept");
    Test.assertMessage(sameIds([1001], update["evicted"]), "oldest evicted");
    // A shrunken limit evicts every excess record, oldest first.
    update = DepartureCacheIndex.update([1001, 1002, 1003, 1004] as Array, 1005, 2);
    Test.assertMessage(sameIds([1004, 1005], update["keys"]), "limit applied");
    Test.assertMessage(sameIds([1001, 1002, 1003], update["evicted"]), "all excess evicted");
    return true;
}

(:test)
function testDepartureCacheIndexMovesRepeatedStopToNewest(logger as Logger) as Boolean {
    var update = DepartureCacheIndex.update([1001, 1002, 1003] as Array, 1001, 3);
    Test.assertMessage(sameIds([1002, 1003, 1001], update["keys"]), "moved to newest");
    Test.assertEqualMessage(0, (update["evicted"] as Array).size(), "no eviction for a known stop");
    Test.assertMessage(update["changed"] as Boolean, "order changed");

    update = DepartureCacheIndex.update([1002, 1003, 1001] as Array, 1001, 3);
    Test.assertMessage(sameIds([1002, 1003, 1001], update["keys"]), "unchanged order");
    Test.assertMessage(!(update["changed"] as Boolean), "no rewrite when already newest");
    return true;
}

(:test)
function testDepartureCacheIndexDropsUntrustedEntries(logger as Logger) as Boolean {
    var stored = [1001, "x", null, 1001, 1002l, {} as Dictionary, 1003.5] as Array;
    var update = DepartureCacheIndex.update(stored, 1004, 8);
    Test.assertMessage(sameIds([1001, 1002, 1004], update["keys"]), "only unique integers");
    Test.assertMessage(update["changed"] as Boolean, "repaired index is written");
    return true;
}
