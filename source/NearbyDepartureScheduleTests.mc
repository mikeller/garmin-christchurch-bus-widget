import Toybox.Lang;
import Toybox.Test;

(:test, :nearby)
function testNearbyDepartureScheduling(logger as Logger) as Boolean {
    var one = [[1000, true, 0]] as Array;
    var selected = NearbyDepartureSchedule.choose(one, 0, 8, [] as Array<Number>, true);
    Test.assertEqualMessage(1, selected.size(), "one favourite, no nearby");
    Test.assertEqualMessage(0, selected[0], "stale visible favourite first");

    for (var f = 1; f <= 16; f += f == 1 ? 2 : 13) {
        for (var nearby = 0; nearby <= 5; nearby += nearby == 0 ? 3 : 2) {
            var pages = [] as Array;
            for (var i = 0; i < f; i++) {
                pages.add([1000 + i, true, 0]);
            }
            for (var i = 0; i < nearby; i++) {
                pages.add([2000 + i, false, 0]);
            }
            var cap = 8;
            selected = NearbyDepartureSchedule.choose(pages, 0, cap,
                [] as Array<Number>, true);
            Test.assertEqualMessage(pages.size() < cap ? pages.size() : cap,
                selected.size(), "page count respects cap");
            Test.assertEqualMessage(0, selected[0], "current stale page first");
            for (var i = 0; i < selected.size(); i++) {
                if (i < f && f >= cap) {
                    Test.assertMessage((pages[selected[i]] as Array)[1] == true,
                        "favourites win age ties");
                }
            }
        }
    }

    var pages = [[10, true, 100], [11, true, 100], [12, true, 100],
                 [20, false, 0], [21, false, 0]] as Array;
    selected = NearbyDepartureSchedule.choose(pages, 2, 3, [] as Array<Number>, false);
    Test.assertEqualMessage(3, selected.size(), "cap of three");
    Test.assertEqualMessage(3, selected[0], "older nearby first despite favourite tie preference");
    Test.assertEqualMessage(4, selected[1], "next old nearby in cycling order");
    Test.assertEqualMessage(2, selected[2], "proximity breaks same-age favourite tie");

    selected = NearbyDepartureSchedule.choose(pages, 2, 3, [20] as Array<Number>, true);
    Test.assertEqualMessage(2, selected[0], "stale visible page is requested");
    Test.assertEqualMessage(4, selected[1], "in-flight page excluded");
    for (var i = 0; i < selected.size(); i++) {
        Test.assertMessage(selected[i] != 3, "never request an in-flight stop");
    }
    selected = NearbyDepartureSchedule.choose(pages, 3, 1, [] as Array<Number>, true);
    Test.assertEqualMessage(3, selected[0], "stale nearby page has visible priority");
    selected = NearbyDepartureSchedule.choose(pages, 3, 1, [20] as Array<Number>, true);
    Test.assertEqualMessage(4, selected[0], "in-flight current page not duplicated");

    var staged = [] as Array;
    for (var i = 0; i < 16; i++) {
        staged.add([1000 + i, true, 0]);
    }
    for (var i = 0; i < 5; i++) {
        staged.add([2000 + i, false, 0]);
    }
    for (var cycle = 0; cycle < 3; cycle++) {
        selected = NearbyDepartureSchedule.choose(staged, 0, 8,
            [] as Array<Number>, false);
        for (var i = 0; i < selected.size(); i++) {
            var row = staged[selected[i]] as Array;
            row[2] = cycle + 1;
        }
    }
    for (var i = 0; i < staged.size(); i++) {
        Test.assertMessage((staged[i] as Array)[2] != 0,
            "all 16 favourites and five nearby serviced within three cycles");
    }
    return true;
}

// The order the search for the best remaining entry gave before the schedule
// was made to look at each entry once: a repeated pass over the entries in
// cycling order, each pass taking the best that is neither in flight nor
// already chosen, nor for a stop already chosen. The test holds the new
// implementation to its results.
(:debug, :nearby)
class NearbyDepartureScheduleReference {
    static function choose(entries as Array, current as Number, cap as Number,
                           inFlight as Array<Number>, currentStale as Boolean) as Array<Number> {
        var chosen = [] as Array<Number>;
        if (entries.size() == 0 || cap <= 0) {
            return chosen;
        }
        var used = [] as Array<Number>;
        if (currentStale && current >= 0 && current < entries.size() &&
            eligible(entries, current, inFlight, used)) {
            chosen.add(current);
            used.add(current);
        }
        while (chosen.size() < cap) {
            var best = -1;
            for (var step = 0; step < entries.size(); step++) {
                var index = (current + step) % entries.size();
                if (!eligible(entries, index, inFlight, used)) {
                    continue;
                }
                if (best < 0) {
                    best = index;
                    continue;
                }
                var entry = entries[index] as Array;
                var previous = entries[best] as Array;
                var age = entry[2] as Number;
                var previousAge = previous[2] as Number;
                if (age < previousAge ||
                    (age == previousAge && entry[1] == true && previous[1] != true)) {
                    best = index;
                }
            }
            if (best < 0) {
                break;
            }
            chosen.add(best);
            used.add(best);
        }
        return chosen;
    }

    private static function eligible(entries as Array, index as Number,
                                     inFlight as Array<Number>, used as Array<Number>) as Boolean {
        var entry = entries[index] as Array;
        var id = entry[0] as Number?;
        if (id == null) {
            return false;
        }
        for (var i = 0; i < inFlight.size(); i++) {
            if (inFlight[i] == id) {
                return false;
            }
        }
        for (var i = 0; i < used.size(); i++) {
            if (used[i] == index || (entries[used[i]] as Array)[0] == id) {
                return false;
            }
        }
        return true;
    }

    static var seed as Number = 12345;

    // A small deterministic generator: the cases must be the same on every run.
    static function random(bound as Number) as Number {
        seed = (seed * 1103515245 + 12345) & 0x7fffffff;
        return (seed >> 8) % bound;
    }
}

(:test, :nearby)
function testNearbyScheduleMatchesTheRepeatedBestSearchAndIsBounded(logger as Logger) as Boolean {
    NearbyDepartureScheduleReference.seed = 20261210;
    var compared = 0;
    for (var c = 0; c < 400; c++) {
        var count = 1 + NearbyDepartureScheduleReference.random(24);
        var idRange = 1 + NearbyDepartureScheduleReference.random(count + 2);
        var entries = [] as Array;
        for (var i = 0; i < count; i++) {
            // Few distinct ids and ages: duplicates and ties are the hard cases.
            var id = NearbyDepartureScheduleReference.random(12) == 0 ? null : 1000 + NearbyDepartureScheduleReference.random(idRange);
            var favourite = NearbyDepartureScheduleReference.random(3) == 0 ? true :
                NearbyDepartureScheduleReference.random(5) == 0 ? null : false;
            entries.add([id, favourite, NearbyDepartureScheduleReference.random(4) * 5]);
        }
        var inFlight = [] as Array<Number>;
        var flying = NearbyDepartureScheduleReference.random(4);
        for (var f = 0; f < flying; f++) {
            inFlight.add(1000 + NearbyDepartureScheduleReference.random(idRange));
        }
        var current = NearbyDepartureScheduleReference.random(count + 3);
        var cap = NearbyDepartureScheduleReference.random(10);
        var stale = NearbyDepartureScheduleReference.random(2) == 0;
        var expected = NearbyDepartureScheduleReference.choose(entries, current, cap, inFlight, stale);
        var actual = NearbyDepartureSchedule.choose(entries, current, cap, inFlight, stale);
        Test.assertEqualMessage(expected.size(), actual.size(), "same number chosen, case " + c);
        for (var i = 0; i < expected.size(); i++) {
            Test.assertEqualMessage(expected[i], actual[i], "same page " + i + " chosen, case " + c);
        }
        compared += expected.size();
    }
    Test.assertMessage(compared > 400, "the cases chose pages");

    // Pages are requested from the refresh tick, which a watch ends when it
    // runs too long. The work to choose them grows with the page count and the
    // cap, not with their product times the number chosen.
    var pages = [] as Array;
    for (var i = 0; i < 16; i++) {
        pages.add([1000 + i, true, 0]);
    }
    for (var i = 0; i < 5; i++) {
        pages.add([2000 + i, false, 0]);
    }
    NearbyWorkBudget.begin();
    var chosen = NearbyDepartureSchedule.choose(pages, 5, 8, [] as Array<Number>, true);
    Test.assertEqualMessage(8, chosen.size(), "eight pages chosen");
    Test.assertMessage(NearbyWorkBudget.iterations <= 2 * pages.size(),
        "one look at each page to find its best, and one to place it");
    return true;
}
